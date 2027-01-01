import { createDecipheriv, createECDH, hkdfSync, randomBytes } from "node:crypto";
import { EventEmitter } from "node:events";
import https from "node:https";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getFirestore, type Firestore } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import webpush from "web-push";
import { affectsPush, parseTarget, vapidKeys, webPushSender, WebPush, type PushTarget, type SendResult } from "../src/web-push";
import { at } from "./helpers";

const p256dh = Buffer.concat([Buffer.from([4]), Buffer.alloc(64, 1)]).toString("base64url");
const auth = Buffer.alloc(16, 2).toString("base64url");
const sub = (name: string) => ({ endpoint: `https://fcm.googleapis.com/fcm/send/${name}`, keys: { p256dh, auth } });

describe("宛先の確認", () => {
  it("ブラウザの配信サービスだけを受け付ける", () => {
    for (const host of ["fcm.googleapis.com", "updates.push.services.mozilla.com", "web.push.apple.com", "wns2-sg2p.notify.windows.com"])
      expect(parseTarget({ endpoint: `https://${host}/x`, keys: { p256dh, auth } }).endpoint).toContain(host);
    for (const endpoint of [
      "https://example.com/x",
      "http://fcm.googleapis.com/x",
      "https://fcm.googleapis.com.example.com/x",
      "https://evilpush.apple.com/x",
      "https://fcm.googleapis.com:8443/x",
      "https://a@fcm.googleapis.com/x",
      "https://169.254.169.254/x",
      "x",
    ])
      expect(() => parseTarget({ endpoint, keys: { p256dh, auth } }), endpoint).toThrow();
    expect(() => parseTarget({ ...sub("a"), keys: { p256dh: "短い", auth } })).toThrow();
    expect(() => parseTarget(null)).toThrow();
  });
});

describe("通知に関係のある変更か", () => {
  it("メモや名前だけなら読まない", () => {
    const d = { start: { toMillis: () => 1 }, status: "planned", kind: "flex", note: "a" };
    expect(affectsPush(d, { ...d, note: "b", title: "x" })).toBe(false);
    expect(affectsPush(d, { ...d, start: { toMillis: () => 2 } })).toBe(true);
    expect(affectsPush(d, { ...d, status: "done" })).toBe(true);
    expect(affectsPush(d, { ...d, notifyOffsets: [5] })).toBe(true);
    expect(affectsPush(undefined, d)).toBe(true);
    expect(affectsPush(d, undefined)).toBe(true);
  });
});

describe("送り方", () => {
  beforeEach(() => void vi.spyOn(console, "error").mockImplementation(() => {}));
  afterEach(() => vi.restoreAllMocks());
  /** 配信サービスのまね。[codes] の順に答える */
  function fakeService(codes: number[]) {
    const seen: { headers: Record<string, string>; body: Buffer }[] = [];
    vi.spyOn(https, "request").mockImplementation(((options: { headers: Record<string, string> }, done: (r: unknown) => void) => {
      const req = new EventEmitter() as EventEmitter & { write(b: Buffer): void; end(): void; setTimeout(): void };
      let body = Buffer.alloc(0);
      req.setTimeout = () => {};
      req.write = (b) => void (body = Buffer.concat([body, b]));
      req.end = () => {
        seen.push({ headers: options.headers, body });
        const res = new EventEmitter() as EventEmitter & { statusCode: number; headers: object };
        res.statusCode = codes[Math.min(seen.length, codes.length) - 1];
        res.headers = {};
        done(res);
        res.emit("end");
      };
      return req;
    }) as never);
    return seen;
  }
  const keys = async () => webpush.generateVAPIDKeys();
  const target = (): PushTarget => {
    // 暗号化には、曲線の上にある本物の鍵が要る
    const pub = createECDH("prime256v1").generateKeys();
    return { ...parseTarget(sub("a")), p256dh: pub.toString("base64url") };
  };

  it("受け取った端末だけが読める形に暗号化し、急ぎとして送る", async () => {
    const seen = fakeService([201]);
    const device = createECDH("prime256v1");
    const pub = device.generateKeys();
    const secret = randomBytes(16);
    const to = { endpoint: sub("a").endpoint, p256dh: pub.toString("base64url"), auth: secret.toString("base64url") };
    expect(await webPushSender(keys, "https://app.labcale.com")(to, "ひみつの予定", { ttl: 600, topic: "abc" })).toBe("sent");
    const { headers, body } = seen[0];
    expect(headers).toMatchObject({ TTL: 600, Urgency: "high", Topic: "abc", "Content-Encoding": "aes128gcm" });
    expect(headers.Authorization).toMatch(/^vapid t=/);
    expect(body.includes(Buffer.from("ひみつ"))).toBe(false);
    // RFC 8291 のとおりに、端末の側で復号する
    const salt = body.subarray(0, 16);
    const sender = body.subarray(21, 21 + body[20]);
    const data = body.subarray(21 + body[20]);
    const info = Buffer.concat([Buffer.from("WebPush: info\0"), pub, sender]);
    const ikm = Buffer.from(hkdfSync("sha256", device.computeSecret(sender), secret, info, 32));
    const cek = Buffer.from(hkdfSync("sha256", ikm, salt, "Content-Encoding: aes128gcm\0", 16));
    const nonce = Buffer.from(hkdfSync("sha256", ikm, salt, "Content-Encoding: nonce\0", 12));
    const d = createDecipheriv("aes-128-gcm", cek, nonce);
    d.setAuthTag(data.subarray(-16));
    const plain = Buffer.concat([d.update(data.subarray(0, -16)), d.final()]);
    expect(plain.subarray(0, -1).toString()).toBe("ひみつの予定");
  });

  it("使われていない宛先・一時的な失敗・断られたとき", async () => {
    const run = async (codes: number[]): Promise<[SendResult, number]> => {
      const seen = fakeService(codes);
      return [await webPushSender(keys, "https://app.labcale.com", 1)(target(), "x", { ttl: 60 }), seen.length];
    };
    expect(await run([410])).toEqual(["gone", 1]);
    expect(await run([404])).toEqual(["gone", 1]);
    expect(await run([503, 201])).toEqual(["sent", 2]);
    expect(await run([500, 500])).toEqual(["failed", 2]);
    expect(await run([403])).toEqual(["failed", 1]);
  });
});

// Firestore のエミュレータがあるときだけ動かす（docs/web-push-setup.md の「テスト」）
describe.skipIf(!process.env.FIRESTORE_EMULATOR_HOST)("登録と送信（Firestore エミュレータ）", () => {
  let app: App;
  let db: Firestore;
  let sent: { to: string; title: string; body: string; ttl: number }[];
  let answer: SendResult;
  let push: WebPush;
  let uid: string;
  let n = 0;

  const settings = { fixed: { enabled: true, offsets: [10] }, flex: { enabled: true, offsets: [0] } };
  const ms = (hm: string, d?: string) => at(hm, d).getTime();
  const register = (name = uid, now = ms("09:00"), s: object = settings, who = uid) =>
    push.register(who, { subscription: sub(name), settings: s, timeZone: "Asia/Tokyo" }, now);
  const ref = (id: string) => db.collection("users").doc(uid).collection("blocks").doc(id);
  const put = (id: string, start: string, extra: object = {}, d?: string) =>
    ref(id).set({ title: id, start: at(start, d), end: new Date(ms(start, d) + 3600_000), kind: "fixed", status: "planned", ...extra });
  /** Cloud Functions の知らせ（予定が変わった）のまね */
  const wrote = async (id: string, when: number) => push.onBlockWrite(uid, id, (await ref(id).get()).data(), when);
  const change = async (id: string, data: object | null, when: string) => {
    await (data ? ref(id).update(data) : ref(id).delete());
    await wrote(id, ms(when));
  };
  const devices = async (who = uid) => (await db.collection("pushDevices").where("uid", "==", who).get()).docs.map((d) => d.data());
  const bodies = () => sent.map((s) => `${s.title} ${s.body}`);

  beforeAll(() => {
    app = initializeApp({ projectId: "demo-push" }, "push");
    db = getFirestore(app);
  });
  afterAll(() => deleteApp(app));
  beforeEach(async () => {
    await db.recursiveDelete(db.collection("pushDevices"));
    uid = `u${n++}`;
    sent = [];
    answer = "sent";
    push = new WebPush(
      db,
      async (to, body, opts) => {
        const m = JSON.parse(body);
        sent.push({ to: to.endpoint.split("/").pop()!, title: m.title, body: m.body, ttl: opts.ttl });
        return answer;
      },
      true,
    );
  });

  it("時刻が来たら1回だけ送る", async () => {
    await put("ゼミ", "10:00");
    await register();
    expect(await push.sendDue(ms("09:49"))).toBe(0);
    expect(await push.sendDue(ms("09:50"))).toBe(1);
    expect(await push.sendDue(ms("09:50"))).toBe(0);
    expect(await push.sendDue(ms("09:51"))).toBe(0);
    expect(sent).toEqual([{ to: uid, title: "ゼミ", body: "10分後に始まります · 10:00–11:00", ttl: 15 * 60 }]);
  });

  it("同時に2つ動いても、二重に送らない", async () => {
    await put("ゼミ", "10:00");
    await register();
    await Promise.all([push.sendDue(ms("09:50")), push.sendDue(ms("09:50"))]);
    expect(sent).toHaveLength(1);
  });

  it("ほかの端末でずらす・完了する・消す・足す・名前を変えると、そのとおりになる", async () => {
    for (const id of ["ずらす", "完了", "消す", "名前"]) await put(id, "10:00");
    await register();
    await change("ずらす", { start: at("10:30"), end: at("11:30") }, "09:10");
    await change("完了", { status: "done" }, "09:10");
    await change("消す", null, "09:10");
    await ref("名前").update({ title: "新しい名前" });
    await put("足す", "10:05", { kind: "flex" });
    await wrote("足す", ms("09:10"));
    await push.sendDue(ms("09:50"));
    expect(bodies()).toEqual(["新しい名前 10分後に始まります · 10:00–11:00"]);
    await push.sendDue(ms("10:05"));
    await push.sendDue(ms("10:20"));
    expect(bodies().slice(1)).toEqual(["足す 今から · 10:05–11:05", "ずらす 10分後に始まります · 10:30–11:30"]);
  });

  it("変更の知らせが届く前でも、古い時刻では送らない", async () => {
    await put("ゼミ", "10:00");
    await register();
    await ref("ゼミ").update({ start: at("15:00"), end: at("16:00") });
    expect(await push.sendDue(ms("09:50"))).toBe(0);
    await wrote("ゼミ", ms("09:49"));
    expect(await push.sendDue(ms("14:50"))).toBe(1);
  });

  it("送ったあとに予定を直しても、同じ通知は出さない。送る前なら残る", async () => {
    await put("ゼミ", "10:00", { notifyOffsets: [10, 0] });
    await register();
    await push.sendDue(ms("09:50"));
    await change("ゼミ", { notifyOffsets: [10, 5, 0] }, "09:52");
    await push.sendDue(ms("09:53"));
    expect(sent).toHaveLength(1);
    // 09:55 を過ぎて、まだ送っていないうちに変えた
    await wrote("ゼミ", ms("09:55") + 1000);
    await register(uid, ms("09:55") + 2000);
    await push.sendDue(ms("09:55") + 3000);
    expect(sent).toHaveLength(2);
  });

  it("たくさんの予定を一度にずらしても、全部直る", async () => {
    const ids = Array.from({ length: 20 }, (_, i) => `b${i}`);
    await Promise.all(ids.map((id) => put(id, "10:00")));
    await register();
    await Promise.all(ids.map((id) => change(id, { start: at("10:15"), end: at("11:15") }, "09:10")));
    expect(await push.sendDue(ms("09:50"))).toBe(0);
    expect(await push.sendDue(ms("10:05"))).toBe(20);
  }, 30_000);

  it("アプリを開かなくても、次の日以降の分を作り直して送る", async () => {
    await put("明後日", "10:00", {}, "2026-12-12");
    await put("一週間後", "12:00", { notifyOffsets: [7 * 1440] }, "2026-12-18");
    await register();
    expect((await devices())[0].queue).toEqual([]);
    await push.sendDue(ms("09:00", "2026-12-11"));
    expect(sent).toHaveLength(0);
    await push.sendDue(ms("12:00", "2026-12-11"));
    await push.sendDue(ms("09:00", "2026-12-12"));
    await push.sendDue(ms("09:50", "2026-12-12"));
    expect(bodies()).toEqual(["一週間後 7日後に始まります · 12月18日(金) 12:00–13:00", "明後日 10分後に始まります · 10:00–11:00"]);
  });

  it("サーバーが止まっていたら、始まる前の分は送り、とっくに始まった分は送らない", async () => {
    await put("始まった", "10:00");
    await put("これから", "10:40", { notifyOffsets: [30] });
    await register();
    await push.sendDue(ms("10:20"));
    expect(sent.map((s) => s.title)).toEqual(["これから"]);
  });

  it("使われていない宛先と、90日開いていない端末は消す", async () => {
    await put("ゼミ", "10:00");
    await register();
    answer = "gone";
    await push.sendDue(ms("09:50"));
    expect(await devices()).toEqual([]);
    answer = "sent";
    await register();
    await push.sendDue(ms("09:00") + 91 * 86400_000);
    expect(await devices()).toEqual([]);
  });

  it("同じ端末で別の人がサインインしたら、前の人の通知は届かない", async () => {
    await put("前の人", "10:00");
    await register("shared");
    await register("shared", ms("09:10"), settings, "other");
    await push.sendDue(ms("09:50"));
    expect(sent).toEqual([]);
    await push.unregister(uid, sub("shared").endpoint); // ほかの人の登録は消せない
    expect(await devices("other")).toHaveLength(1);
    await expect(push.sendTest(uid, sub("shared").endpoint)).rejects.toThrow();
    await push.unregister("other", sub("shared").endpoint);
    expect(await devices("other")).toHaveLength(0);
  });

  it("端末は10台まで。アカウントを消すと全部消える", async () => {
    for (let i = 0; i < 12; i++) await register(`d${i}`, ms("09:00") + i);
    const left = (await devices()).map((d) => d.endpoint.split("/").pop());
    expect(left).toHaveLength(10);
    expect(left).not.toContain("d0");
    await push.deleteUser(uid);
    expect(await devices()).toEqual([]);
  });

  it("公開するまでは、印を付けた人だけが使える", async () => {
    const closed = new WebPush(db, async () => "sent", false);
    await expect(closed.register(uid, { subscription: sub("a"), settings })).rejects.toThrow("準備中");
    await db.collection("aiAccounts").doc(uid).set({ webPushTester: true });
    await closed.register(uid, { subscription: sub("a"), settings });
    await closed.sendTest(uid, sub("a").endpoint);
  });

  it("鍵は1組だけ作る", async () => {
    await db.recursiveDelete(db.collection("serverConfig"));
    const all = await Promise.all([vapidKeys(db), vapidKeys(db), vapidKeys(db)]);
    expect(new Set(all.map((k) => k.privateKey)).size).toBe(1);
    expect(await vapidKeys(db)).toEqual(all[0]);
  });
});
