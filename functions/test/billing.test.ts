import { describe, expect, it, vi } from "vitest";
import { currentPlan, isStale, planFromSubscriber, refreshPlan, userIdsFromEvent, verifyWebhookAuth, type FetchLike } from "../src/billing";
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

  it("RevenueCat に届かないときは、期限内の保存したプランを使う。無ければ未加入", async () => {
    const store = new MemoryStore();
    const down: FetchLike = async () => ({ ok: false, status: 503, json: async () => ({}) });
    vi.spyOn(console, "error").mockImplementation(() => {});
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).toBe("none");
    await store.setPlan("u1", { plan: "mini", expiresAt: "2027-01-01T00:00:00Z", checkedAt: "2026-12-01T00:00:00Z" });
    expect(await currentPlan(store, "u1", { apiKey: "k", now, fetch: down })).toBe("mini");
    await expect(refreshPlan(store, "u1", { apiKey: undefined, now })).rejects.toThrow("RevenueCat");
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
