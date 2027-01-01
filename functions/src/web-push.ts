import { createHash } from "node:crypto";
import { FieldPath, type DocumentData, type Firestore, type Transaction } from "firebase-admin/firestore";
import webpush from "web-push";
import { fireTimes, parsePushSettings, pushMessage, type PushBlock, type PushMessage, type PushSettings } from "./push-plan";
import { blockFromDoc } from "./store/firestore-source";
import { safeTimeZone } from "./time";

// Web 版（パソコン・ホーム画面に追加したスマホ）の予定の通知。ブラウザを閉じていても届く「Web プッシュ」で送る。
//
// - 端末ごとに pushDevices/{宛先のハッシュ} を1つ作り、これから25時間に送る通知の時刻（queue）を入れておく
// - 1分ごとに、時刻が来た端末だけを読んで送る（sendDue）
// - 予定が変わったら、その予定に印（dirty）を付け、次の1分でその予定の分だけ queue を直す（onBlockWrite）
//   「遅れた？」で何十件も一度にずらすので、その場で queue を直すと、同じ記録への書き込みがぶつかって遅れる
// - 送る直前に予定を読み直すので、ずらした・完了した・消した予定の古い通知は届かない
// - 中身はブラウザとのあいだで暗号化する（配信する会社には読めない。Web プッシュの決まり）
//
// pushDevices・serverConfig は firestore.rules に書いていないので、アプリからは読み書きできない。

/**
 * だれでも使えるようにするか。false のあいだは、Firebase コンソールで
 * aiAccounts/{uid} に webPushTester: true を付けた人だけが使える（docs/web-push-setup.md）。
 */
export const WEB_PUSH_PUBLIC = false;

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
/** この先どれだけの通知を queue に入れておくか（1日に1回、作り直す） */
const PLAN_AHEAD = 25 * HOUR;
/** いちばん前の通知（7日前）の分だけ、先の予定まで読む */
const MAX_OFFSET = 7 * DAY;
/** 予定の始まりからこれ以上過ぎた通知は、もう出さない */
const TOO_LATE = 5 * MINUTE;
/** アプリをこれだけ開いていない端末には、送るのをやめる */
const UNUSED = 90 * DAY;
const MAX_DEVICES = 10;
/** 1分の区切りより少し早く動いても、その分を送れるようにする */
const EARLY = 5_000;

/** ブラウザの会社の配信サービス。ほかの宛先には送らない（サーバーから好きな所へ送らせる悪用を防ぐ） */
const PUSH_HOSTS = [
  /^fcm\.googleapis\.com$/, // Chrome・Edge（Android）など
  /^jmt17\.google\.com$/, // Chrome（一部の端末）
  /^updates\.push\.services\.mozilla\.com$/, // Firefox
  /^([a-z0-9-]+\.)*push\.apple\.com$/, // Safari
  /^([a-z0-9-]+\.)*notify\.windows\.com$/, // Edge
];

export class WebPushError extends Error {
  constructor(
    readonly code: "invalid-argument" | "failed-precondition" | "not-found" | "unavailable",
    message: string,
  ) {
    super(message);
  }
}

export type PushTarget = { endpoint: string; p256dh: string; auth: string };
/** 送った結果。gone は、もう使われていない宛先 */
export type SendResult = "sent" | "gone" | "failed";
export type PushSender = (to: PushTarget, body: string, opts: { ttl: number; topic?: string }) => Promise<SendResult>;

type Queued = { b: string; t: number };
type Device = PushTarget & {
  uid: string;
  settings: PushSettings;
  timeZone: string;
  queue: Queued[];
  /** 変わった予定と、変わった時刻。次に sendDue が queue を直す */
  dirty: Record<string, number>;
  /** queue に入れてある範囲の終わり */
  planUntil: number;
  /** 次に queue を作り直す時刻 */
  replanAt: number;
  /** 次に何かをする時刻（queue の先頭か replanAt の早いほう） */
  nextAt: number;
  /** アプリから最後に登録した時刻 */
  seenAt: number;
};

export function parseTarget(raw: unknown): PushTarget {
  const s = raw as { endpoint?: unknown; keys?: { p256dh?: unknown; auth?: unknown } } | null | undefined;
  const bad = () => new WebPushError("invalid-argument", "このブラウザの通知の宛先を登録できませんでした");
  const endpoint = s?.endpoint;
  const p256dh = s?.keys?.p256dh;
  const auth = s?.keys?.auth;
  if (typeof endpoint !== "string" || endpoint.length > 1000 || typeof p256dh !== "string" || typeof auth !== "string") throw bad();
  let url: URL;
  try {
    url = new URL(endpoint);
  } catch {
    throw bad();
  }
  if (url.protocol !== "https:" || url.port || url.username || !PUSH_HOSTS.some((h) => h.test(url.hostname))) {
    console.warn("知らない配信サービスの宛先を断りました", url.hostname);
    throw bad();
  }
  if (Buffer.from(p256dh, "base64url").length !== 65 || Buffer.from(auth, "base64url").length !== 16) throw bad();
  return { endpoint: url.href, p256dh, auth };
}

const deviceId = (endpoint: string) => createHash("sha256").update(endpoint).digest("hex");
const sortQueue = (q: Queued[]) => q.sort((a, b) => a.t - b.t || (a.b < b.b ? -1 : 1));
const nextOf = (d: Pick<Device, "queue" | "replanAt">) => Math.min(d.queue[0]?.t ?? Infinity, d.replanAt);

export class WebPush {
  constructor(
    private db: Firestore,
    private send: PushSender,
    private isPublic = WEB_PUSH_PUBLIC,
  ) {}

  private get devices() {
    return this.db.collection("pushDevices");
  }
  private block(uid: string, id: string) {
    return this.db.collection("users").doc(uid).collection("blocks").doc(id);
  }

  /** この人が Web の通知を使えるか。使えなければエラー */
  async requireAllowed(uid: string): Promise<void> {
    if (this.isPublic) return;
    if ((await this.db.collection("aiAccounts").doc(uid).get()).get("webPushTester") === true) return;
    throw new WebPushError("failed-precondition", "Web 版の通知は準備中です");
  }

  /** この端末を登録する（設定を変えたとき・アプリを開いたときにも呼ばれる）。別の人が使っていた端末なら、その人の分は消える */
  async register(uid: string, data: { subscription?: unknown; settings?: unknown; timeZone?: unknown }, now = Date.now()): Promise<void> {
    await this.requireAllowed(uid);
    const target = parseTarget(data.subscription);
    const device = {
      ...target,
      uid,
      settings: parsePushSettings(data.settings),
      timeZone: safeTimeZone(typeof data.timeZone === "string" ? data.timeZone : null),
      seenAt: now,
    };
    const ref = this.devices.doc(deviceId(target.endpoint));
    await this.db.runTransaction(async (tx) => {
      const old = (await tx.get(ref)).data() as Device | undefined;
      const plan = await this.plan(tx, device, now);
      // 時刻が来ていて、まだ送っていない分は残す
      const waiting = old?.uid === uid ? old.queue.filter((q) => q.t <= now) : [];
      const queue = [...waiting, ...plan.queue];
      tx.set(ref, { ...device, ...plan, queue, dirty: {}, nextAt: nextOf({ queue, replanAt: plan.replanAt }) });
    });
    // 使わなくなった端末がたまらないように、古いものから消す
    const mine = await this.devices.where("uid", "==", uid).get();
    const old = mine.docs.sort((a, b) => b.get("seenAt") - a.get("seenAt")).slice(MAX_DEVICES);
    await Promise.all(old.map((d) => d.ref.delete()));
  }

  async unregister(uid: string, endpoint: unknown): Promise<void> {
    if (typeof endpoint !== "string") throw new WebPushError("invalid-argument", "通知の宛先がありません");
    const ref = this.devices.doc(deviceId(endpoint));
    await this.db.runTransaction(async (tx) => {
      if ((await tx.get(ref)).get("uid") === uid) tx.delete(ref);
    });
  }

  /** 登録してある端末に、確かめるための通知を送る */
  async sendTest(uid: string, endpoint: unknown, now = Date.now()): Promise<void> {
    const ref = typeof endpoint === "string" ? this.devices.doc(deviceId(endpoint)) : null;
    const device = (await ref?.get())?.data() as Device | undefined;
    if (!ref || device?.uid !== uid) throw new WebPushError("not-found", "この端末は登録されていません。通知をオンにし直してください");
    const body = "予定の通知は、このように届きます";
    const message = { title: "通知のテスト", body, lateBody: body, at: now, tag: "test", day: "" } satisfies PushMessage;
    const result = await this.send(device, JSON.stringify(message), { ttl: 300 });
    if (result === "gone") {
      await ref.delete();
      throw new WebPushError("not-found", "通知の宛先が古くなっています。通知をオフにして、もう一度オンにしてください");
    }
    if (result === "failed") throw new WebPushError("unavailable", "通知を送れませんでした。時間をおいてもう一度お試しください");
  }

  /** これから送る通知を、予定を読んで決める */
  private async plan(
    tx: Transaction,
    device: Pick<Device, "uid" | "settings">,
    now: number,
  ): Promise<Pick<Device, "queue" | "planUntil" | "replanAt" | "nextAt">> {
    const planUntil = now + PLAN_AHEAD;
    const replanAt = now + DAY;
    const snap = await tx.get(
      this.db
        .collection("users")
        .doc(device.uid)
        .collection("blocks")
        .where("start", ">", new Date(now))
        .where("start", "<=", new Date(planUntil + MAX_OFFSET)),
    );
    const queue = sortQueue(
      snap.docs.flatMap((d) => {
        const b = blockFromDoc(d.id, d.data());
        return b ? queueFor(b, device.settings, now, planUntil) : [];
      }),
    );
    return { queue, planUntil, replanAt, nextAt: nextOf({ queue, replanAt }) };
  }

  /** 予定が変わったら（[after] は変わったあと。消えたら undefined）、通知に関係があれば印を付ける */
  async onBlockWrite(uid: string, blockId: string, after: DocumentData | undefined, changedAt: number): Promise<void> {
    const mine = await this.devices.where("uid", "==", uid).get();
    const block = after ? blockFromDoc(blockId, after) : null;
    await Promise.all(
      mine.docs.map(async (doc) => {
        const device = doc.data() as Device;
        const planned = device.queue.some((q) => q.b === blockId);
        // 遠い先の予定なら、毎日の作り直しで入るので何もしない
        if (!planned && !(block && queueFor(block, device.settings, changedAt, device.planUntil).length)) return;
        // nextAt を過ぎた時刻にすると、次の1分で sendDue が読む
        await doc.ref.update(new FieldPath("dirty", blockId), changedAt, "nextAt", changedAt).catch((err: { code?: number }) => {
          if (err.code !== 5) throw err; // 5 は、ちょうど登録が消えたとき
        });
      }),
    );
  }

  /** 時刻が来た通知を送る（1分ごとに動く）。送った数を返す */
  async sendDue(now = Date.now(), deadline = Date.now() + 45_000): Promise<number> {
    let sent = 0;
    for (;;) {
      const due = await this.devices.where("nextAt", "<=", now + EARLY).orderBy("nextAt").limit(200).get();
      for (let i = 0; i < due.docs.length; i += 25) {
        const results = await Promise.allSettled(due.docs.slice(i, i + 25).map((d) => this.sendDevice(d.id, now)));
        for (const r of results) {
          if (r.status === "fulfilled") sent += r.value;
          else console.error("通知を送れませんでした", r.reason);
        }
      }
      // 送りきれなければ次の1分に続ける（遅れた分も、予定の始まりまでは送る）
      if (due.size < 200 || Date.now() > deadline) return sent;
    }
  }

  /** 印の付いた予定を読み直し、その分の時刻を入れ直した queue を返す */
  private async applyChanges(tx: Transaction, device: Device): Promise<Queued[]> {
    const changed = Object.entries(device.dirty);
    if (!changed.length) return device.queue;
    const docs = await tx.getAll(...changed.map(([id]) => this.block(device.uid, id)));
    const queue = device.queue.filter((q) => !(q.b in device.dirty));
    docs.forEach((doc, i) => {
      const [id, changedAt] = changed[i];
      const block = doc.exists ? blockFromDoc(id, doc.data()!) : null;
      if (!block) return;
      const times = fireTimes(block, device.settings);
      // 時刻が来ていて、まだ送っていない分は残す。それより前の時刻は、もう送ったか、作ったときに過ぎていた
      queue.push(...device.queue.filter((q) => q.b === id && q.t <= changedAt && times.includes(q.t)));
      queue.push(...queueFor(block, device.settings, changedAt, device.planUntil));
    });
    return sortQueue(queue);
  }

  private async sendDevice(id: string, now: number): Promise<number> {
    const ref = this.devices.doc(id);
    // 先に「送った」ことにしてから送る。途中で止まったときに、同じ通知が2回届くより、1回届かないほうを選ぶ
    const claimed = await this.db.runTransaction(async (tx) => {
      const device = (await tx.get(ref)).data() as Device | undefined;
      if (!device || device.nextAt > now + EARLY) return null;
      if (now - device.seenAt > UNUSED) {
        tx.delete(ref);
        return null;
      }
      const queue = await this.applyChanges(tx, device);
      const due = queue.filter((q) => q.t <= now + EARLY);
      const rest = queue.filter((q) => q.t > now + EARLY);
      const next =
        device.replanAt <= now + EARLY
          ? await this.plan(tx, device, now + EARLY)
          : { queue: rest, nextAt: nextOf({ queue: rest, replanAt: device.replanAt }) };
      tx.update(ref, { ...next, dirty: {} });
      return { device, due };
    });
    if (!claimed?.due.length) return 0;

    const { device, due } = claimed;
    const ids = [...new Set(due.map((q) => q.b))];
    const docs = await this.db.getAll(...ids.map((b) => this.block(device.uid, b)));
    const blocks = new Map(docs.map((d) => [d.id, d.exists ? blockFromDoc(d.id, d.data()!) : null]));
    let sent = 0;
    for (const { b, t } of due) {
      const block = blocks.get(b);
      // 予定が変わって、この時刻の通知はいらなくなった（新しい時刻は、印を見て次の1分に入れる）
      if (!block || !fireTimes(block, device.settings).includes(t)) continue;
      const until = block.start.getTime() + TOO_LATE - now;
      if (until <= 0) continue;
      const result = await this.send(device, JSON.stringify(pushMessage(block, t, device.timeZone)), {
        ttl: Math.ceil(until / 1000),
        // 圏外のあいだに同じ予定の通知がたまったら、新しいものだけ届ける
        topic: createHash("sha256").update(b).digest("base64url").slice(0, 32),
      });
      if (result === "gone") {
        await ref.delete();
        return sent;
      }
      if (result === "sent") sent++;
    }
    return sent;
  }

  async deleteUser(uid: string): Promise<void> {
    const mine = await this.devices.where("uid", "==", uid).get();
    await Promise.all(mine.docs.map((d) => d.ref.delete()));
  }
}

function queueFor(b: PushBlock, settings: PushSettings, after: number, until: number): Queued[] {
  return fireTimes(b, settings)
    .filter((t) => t > after && t <= until)
    .map((t) => ({ b: b.id, t }));
}

/** 通知に関係のある変更か（メモや色だけの変更では、何も読まない） */
export function affectsPush(before: DocumentData | undefined, after: DocumentData | undefined): boolean {
  if (!before || !after) return true;
  const key = (d: DocumentData) =>
    JSON.stringify([d.start?.toMillis?.() ?? null, d.status, d.kind, d.addonId ?? null, d.externalId ?? null, d.notifyOffsets ?? null]);
  return key(before) !== key(after);
}

export type VapidKeys = { publicKey: string; privateKey: string };

/** 送り主の証明に使う鍵。はじめて使うときに作り、serverConfig/webPush にしまう（人が用意しなくてよい） */
export async function vapidKeys(db: Firestore): Promise<VapidKeys> {
  const ref = db.collection("serverConfig").doc("webPush");
  const saved = (await ref.get()).data() as VapidKeys | undefined;
  if (saved?.publicKey && saved.privateKey) return { publicKey: saved.publicKey, privateKey: saved.privateKey };
  return db.runTransaction(async (tx) => {
    const again = (await tx.get(ref)).data() as VapidKeys | undefined;
    if (again?.publicKey && again.privateKey) return { publicKey: again.publicKey, privateKey: again.privateKey };
    const keys = webpush.generateVAPIDKeys();
    tx.set(ref, keys);
    return keys;
  });
}

/** 本物の送り方。[contact] は、配信サービスが困ったときに見る URL */
export function webPushSender(keys: () => Promise<VapidKeys>, contact: string, retryAfterMs = 1_000): PushSender {
  return async (to, body, { ttl, topic }) => {
    const vapid = await keys();
    for (let tries = 1; ; tries++) {
      try {
        await webpush.sendNotification({ endpoint: to.endpoint, keys: { p256dh: to.p256dh, auth: to.auth } }, body, {
          vapidDetails: { subject: contact, ...vapid },
          TTL: ttl,
          urgency: "high",
          timeout: 10_000,
          ...(topic ? { topic } : {}),
        });
        return "sent";
      } catch (err) {
        const status = (err as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) return "gone";
        const retry = status === undefined || status === 429 || status >= 500;
        if (!retry || tries >= 2) {
          // 宛先は、その端末に送るための秘密なので記録しない
          console.error("通知の配信サービスに断られました", new URL(to.endpoint).hostname, status ?? (err as Error).message);
          return "failed";
        }
        await new Promise((r) => setTimeout(r, retryAfterMs));
      }
    }
  };
}
