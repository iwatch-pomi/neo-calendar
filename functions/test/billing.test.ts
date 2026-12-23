import { describe, expect, it, vi } from "vitest";
import { currentPlan, deleteSubscriber, isStale, planFromSubscriber, PlanUnknownError, refreshPlan, userIdsFromEvent, verifyWebhookAuth, type FetchLike } from "../src/billing";
import { MemoryStore } from "../src/store/memory";

const now = new Date("2026-12-10T00:00:00Z");
const subscriber = (entitlements: Record<string, unknown>) => ({ subscriber: { entitlements } });
const ok = (body: unknown): FetchLike => vi.fn(async () => ({ ok: true, status: 200, json: async () => body }));

describe("RevenueCat", () => {
  it("有効なエンタイトルメントのうち、いちばん上のプランを採る", () => {
    const body = subscriber({
      mini: { expires_date: "2027-02-01T00:00:00Z" },
      plus: { expires_date: "2027-01-01T00:00:00Z" },
    });
    expect(planFromSubscriber(body, now)).toEqual({ plan: "plus", expiresAt: "2027-01-01T00:00:00Z" });
    // 期限切れ・知らないエンタイトルメントは数えない
    expect(planFromSubscriber(subscriber({ plus: { expires_date: "2026-12-01T00:00:00Z" }, pro: { expires_date: "2027-01-01T00:00:00Z" } }), now).plan).toBe("none");
    expect(planFromSubscriber(subscriber({}), now)).toEqual({ plan: "none", expiresAt: null });
    expect(planFromSubscriber(subscriber({ mini: { expires_date: "2027-01-01T00:00:00Z" } }), now)).toEqual({
      plan: "mini",
      expiresAt: "2027-01-01T00:00:00Z",
    });
  });

  it("支払いの猶予期間中は有効のまま", () => {
    const body = subscriber({ plus: { expires_date: "2026-12-01T00:00:00Z", grace_period_expires_date: "2026-12-15T00:00:00Z" } });
    expect(planFromSubscriber(body, now).plan).toBe("plus");
  });

  it("問い合わせて保存し、新しいうちは問い合わせない", async () => {
    const store = new MemoryStore();
    const fetch = ok(subscriber({ plus: { expires_date: "2027-01-01T00:00:00Z" } }));
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch })).toBe("plus");
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch })).toBe("plus");
    expect(fetch).toHaveBeenCalledTimes(1);
    expect(isStale(await store.getPlan("u1"), new Date(now.getTime() + 2 * 60 * 60 * 1000))).toBe(true);
  });

  it("RevenueCat に届かないときは、保存したプランを使う（期限のあとも3日まで）。分からなければ未加入とは言わない", async () => {
    const store = new MemoryStore();
    const down: FetchLike = async () => ({ ok: false, status: 503, json: async () => ({}) });
    vi.spyOn(console, "error").mockImplementation(() => {});
    await expect(currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).rejects.toThrow(PlanUnknownError);
    await store.setPlan("u1", { plan: "mini", expiresAt: "2027-01-01T00:00:00Z", checkedAt: "2026-12-01T00:00:00Z" });
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).toBe("mini");
    // 更新日を過ぎた直後に障害が起きても止めない。3日を超えたら「分からない」
    await store.setPlan("u1", { plan: "plus", expiresAt: "2026-12-09T00:00:00Z", checkedAt: "2026-12-08T00:00:00Z" });
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).toBe("plus");
    await store.setPlan("u1", { plan: "plus", expiresAt: "2026-12-06T00:00:00Z", checkedAt: "2026-12-05T00:00:00Z" });
    await expect(currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).rejects.toThrow(PlanUnknownError);
    // 最後に確かめたときに未加入なら、未加入のまま
    await store.setPlan("u1", { plan: "none", expiresAt: null, checkedAt: "2026-12-05T00:00:00Z" });
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).toBe("none");
    await expect(refreshPlan(store, "u1", { apiKey: undefined, now })).rejects.toThrow("RevenueCat");
  });

  it("自動更新のままなら、更新が届くまで1時間は有効。解約・返金した人は期限で終わる", () => {
    const body = (sub: Record<string, unknown>) => ({
      subscriber: {
        entitlements: { plus: { expires_date: "2026-12-09T23:30:00Z", product_identifier: "p" } },
        subscriptions: { p: { unsubscribe_detected_at: null, refunded_at: null, ...sub } },
      },
    });
    const r = planFromSubscriber(body({}), now);
    expect(r.plan).toBe("plus");
    // 期限は延ばさないので、次に使うときに必ず読み直す
    expect(isStale({ ...r, checkedAt: now.toISOString() }, now)).toBe(true);
    expect(planFromSubscriber(body({}), new Date("2026-12-10T00:31:00Z")).plan).toBe("none");
    expect(planFromSubscriber(body({ unsubscribe_detected_at: "2026-12-05T00:00:00Z" }), now).plan).toBe("none");
    expect(planFromSubscriber(body({ refunded_at: "2026-12-05T00:00:00Z" }), now).plan).toBe("none");
  });

  it("「未加入」は5分で読み直す（別の端末での購入や、遅れた更新をすぐ反映する）", async () => {
    const store = new MemoryStore();
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: ok(subscriber({})) })).toBe("none");
    const paid = ok(subscriber({ plus: { expires_date: "2027-01-01T00:00:00Z" } }));
    expect(await currentPlan(store, "u1", { apiKey: "k", now: new Date(now.getTime() + 60_000), fetch: paid })).toBe("none");
    expect(await currentPlan(store, "u1", { apiKey: "k", now: new Date(now.getTime() + 6 * 60_000), fetch: paid })).toBe("plus");
  });

  it("アカウントを消したら RevenueCat のユーザーも消す。いなければ何もしない", async () => {
    const gone = vi.fn(async () => ({ ok: false, status: 404, json: async () => ({}) }));
    await deleteSubscriber("u/1", { apiKey: "k", fetch: gone });
    expect(gone).toHaveBeenCalledWith("https://api.revenuecat.com/v1/subscribers/u%2F1", expect.objectContaining({ method: "DELETE" }));
    await expect(deleteSubscriber("u1", { apiKey: "k", fetch: async () => ({ ok: false, status: 500, json: async () => ({}) }) })).rejects.toThrow("500");
  });

  it("webhook の鍵を確かめ、読み直すユーザーを取り出す", () => {
    expect(verifyWebhookAuth("Bearer s3cret", "s3cret")).toBe(true);
    expect(verifyWebhookAuth("s3cret", "s3cret")).toBe(true);
    expect(verifyWebhookAuth("wrong", "s3cret")).toBe(false);
    expect(verifyWebhookAuth(undefined, "s3cret")).toBe(false);
    expect(verifyWebhookAuth("x", undefined)).toBe(false);
    expect(
      userIdsFromEvent({ event: { app_user_id: "u1", original_app_user_id: "$RCAnonymousID:abc", transferred_to: ["u2"], aliases: ["a/b"] } }),
    ).toEqual(["u1", "u2"]);
  });
});
