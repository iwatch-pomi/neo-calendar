import { beforeEach, describe, expect, it } from "vitest";
import { combinePlans, currentPlan, refreshPlan, subscriptionsFromSubscriber, type FetchLike } from "../src/billing";
import { handleStatus } from "../src/handlers";
import { MemoryStore } from "../src/store/memory";
import { isLive, isUsable, type SubscriptionInfo } from "../src/subscriptions";
import {
  WebBillingError,
  createCheckout,
  createPortal,
  deleteStripeCustomer,
  handleStripeEvent,
  isLiveKey,
  readStripeSubscriptions,
  webPurchaseAllowed,
  type WebBillingDeps,
} from "../src/web-billing";
import { FakeStripe } from "./fake-stripe";
import { source } from "./helpers";

// 共通アカウントの「二重課金」と「権利の同期」。
// iPhone・Web のどの端末も handleStatus（aiStatus）の同じ答えを見るので、ここで確かめれば全端末の分になる。

const DAY = 24 * 60 * 60 * 1000;
const origin = "https://app.labcale.com";
const user = { uid: "u1", email: "taro@example.com" };

let store: MemoryStore;
let stripe: FakeStripe;
/** RevenueCat の返事（App Store の契約） */
let appStore: Record<string, Record<string, unknown>>;
let users: Set<string>;
let deps: WebBillingDeps & { userExists: (uid: string) => Promise<boolean> };

const planOptions = () => ({
  apiKey: "k",
  now: stripe.now,
  fetch: (async () => ({ ok: true, status: 200, json: async () => subscriber() })) as FetchLike,
  webSubscriptions: (uid: string) => readStripeSubscriptions(deps, uid),
});
const subscriber = () => ({
  subscriber: {
    subscriptions: appStore,
    entitlements: Object.fromEntries(
      Object.entries(appStore).map(([id, s]) => [id.includes("plus") ? "plus" : "mini", { ...s, product_identifier: id }]),
    ),
  },
});
/** iPhone でも Web でも、アプリが見る答え */
const status = async () =>
  handleStatus({
    store,
    userId: "u1",
    source: source(),
    now: stripe.now,
    plan: () => currentPlan(store, "u1", planOptions()),
    webPurchase: () => webPurchaseAllowed(deps, "u1"),
  });
const later = (ms: number) => (stripe.now = new Date(stripe.now.getTime() + ms));
const iso = (ms: number) => new Date(stripe.now.getTime() + ms).toISOString();
const buyOnIphone = (plan: "mini" | "plus", extra = {}) => {
  appStore = {
    [plan === "plus" ? "neocalendar_ai_plus_monthly" : "neocalendar_mini_monthly"]: { store: "app_store", expires_date: iso(30 * DAY), ...extra },
  };
};
const checkout = (plan = "plus") => createCheckout(deps, user, { plan, origin });
const reasonOf = (p: Promise<unknown>) => p.then(() => "ok", (e: WebBillingError) => e.reason);
/** Web で申し込んで支払い、Stripe の知らせが届くまで */
async function buyOnWeb(plan = "plus") {
  const r = stripe.pay((await checkout(plan)).url);
  await handleStripeEvent(deps, stripe.completed(r));
  return r.subscription;
}
const notify = (type: string, sub: string) => handleStripeEvent(deps, stripe.event(type, stripe.subs.get(sub)!));

beforeEach(() => {
  store = new MemoryStore();
  stripe = new FakeStripe(new Date("2027-02-01T03:00:00Z"));
  appStore = {};
  users = new Set(["u1"]);
  deps = {
    store,
    stripe: stripe.client,
    livemode: true,
    refresh: (uid) => refreshPlan(store, uid, planOptions()),
    userExists: async (uid) => users.has(uid),
    get now() {
      return stripe.now;
    },
  };
});

describe("Web で申し込む", () => {
  it("支払うと、知らせが届いたときから、どの端末でもプランが使える", async () => {
    expect(await status()).toMatchObject({ plan: "none", subscriptions: [], webPurchase: true });
    await buyOnWeb();
    expect(await status()).toMatchObject({
      plan: "plus",
      subscriptions: [{ store: "stripe", plan: "plus", willRenew: true, billingIssue: false, expiresAt: "2027-03-01T03:00:00.000Z" }],
    });
  });

  it("知らせが届く前でも、戻ってきたアプリが聞き直せば使える", async () => {
    await status();
    stripe.pay((await checkout()).url);
    await refreshPlan(store, "u1", planOptions());
    expect((await status()).plan).toBe("plus");
  });

  it("申し込みの画面には、本人の印・カードだけ・戻る先・更新と解約の説明が付く", async () => {
    await checkout("mini");
    const p = [...stripe.sessionMap.values()][0]!.params;
    expect(p).toMatchObject({
      mode: "subscription",
      line_items: [{ price: "price_mini", quantity: 1 }],
      allowed_payment_method_types: ["card"],
      subscription_data: { metadata: { uid: "u1" } },
      success_url: "https://app.labcale.com/?purchase=done",
    });
    expect(JSON.stringify(p.custom_text)).toContain("自動で更新");
    expect(JSON.stringify(p.custom_text)).toContain("解約");
  });

  it("ほかのサイトへは戻さず、知らないプランは受け付けない", async () => {
    expect(await reasonOf(createCheckout(deps, user, { plan: "plus", origin: "https://evil.example" }))).toBe("origin");
    expect(await reasonOf(createCheckout(deps, user, { plan: "pro", origin }))).toBe("plan");
    expect(await reasonOf(createCheckout(deps, user, null))).toBe("origin");
  });

  it("Stripe の価格が画面の値段と違うときは売らない", async () => {
    stripe.priceList[1]!.unit_amount = 4800;
    expect(await reasonOf(checkout())).toBe("price");
  });

  it("Apple の非公開アドレスは Stripe に渡さない", async () => {
    await createCheckout(deps, { uid: "u1", email: "x@privaterelay.appleid.com" }, { plan: "mini", origin });
    expect([...stripe.customerMap.values()][0]!.email).toBeUndefined();
  });

  it("テスト用の鍵のあいだは、決めた人だけが申し込める", async () => {
    deps.livemode = false;
    expect((await status()).webPurchase).toBe(false);
    expect(await reasonOf(checkout())).toBe("not_available");
    store.testers.add("u1");
    expect((await status()).webPurchase).toBe(true);
    expect(await reasonOf(checkout())).toBe("ok");
    expect([isLiveKey("sk_live_x"), isLiveKey("rk_live_x"), isLiveKey("sk_test_x")]).toEqual([true, true, false]);
  });
});

describe("二重課金を防ぐ", () => {
  it("App Store で契約中なら、Web では申し込めない（プランが違っても、解約の予約中でも期限までは）", async () => {
    buyOnIphone("mini");
    expect(await reasonOf(checkout("plus"))).toBe("subscribed_elsewhere");
    buyOnIphone("mini", { unsubscribe_detected_at: iso(-DAY) });
    expect(await reasonOf(checkout("plus"))).toBe("subscribed_elsewhere");
    expect(stripe.sessionMap.size).toBe(0);
    // 期限を過ぎたら申し込める
    later(31 * DAY);
    expect(await reasonOf(checkout("plus"))).toBe("ok");
  });

  it("保存してある答えが古くても、申し込みの前に聞き直して止める", async () => {
    await status();
    buyOnIphone("plus");
    expect((await status()).plan).toBe("none");
    expect(await reasonOf(checkout())).toBe("subscribed_elsewhere");
  });

  it("App Store が支払いをやり直しているあいだも、申し込めない（60日まで）", async () => {
    buyOnIphone("plus", { expires_date: iso(-2 * DAY), billing_issues_detected_at: iso(-2 * DAY) });
    expect((await status()).plan).toBe("none");
    expect(await status()).toMatchObject({ subscriptions: [{ store: "app_store", billingIssue: true }] });
    expect(await reasonOf(checkout())).toBe("subscribed_elsewhere");
    later(60 * DAY);
    expect(await reasonOf(checkout())).toBe("ok");
  });

  it("App Store か Stripe に届かないときは、申し込ませない", async () => {
    stripe.down = true;
    await expect(checkout()).rejects.toThrow();
    stripe.down = false;
    deps.refresh = async () => {
      throw new Error("RevenueCat から読めませんでした（500）");
    };
    await expect(checkout()).rejects.toThrow("RevenueCat");
    expect(stripe.sessionMap.size).toBe(0);
  });

  it("2つのタブで申し込みを開いても、払えるのは最後の1つだけ", async () => {
    const first = await checkout();
    const second = await checkout();
    expect(() => stripe.pay(first.url)).toThrow("無効");
    stripe.pay(second.url);
    expect(stripe.subs.size).toBe(1);
  });

  it("同時に2回押しても、申し込みの画面は1つだけ", async () => {
    const results = await Promise.all([reasonOf(checkout()), reasonOf(checkout())]);
    expect(results.sort()).toEqual(["busy", "ok"]);
    // 終わったら、また申し込める
    expect(await reasonOf(checkout())).toBe("ok");
  });

  it("Web で契約中にもう一度申し込むと、新しい契約ではなく、変更の画面になる", async () => {
    const sub = await buyOnWeb("mini");
    await checkout("plus");
    expect(stripe.sessionMap.size).toBe(1);
    expect(stripe.portals[0]!.flow_data).toMatchObject({
      type: "subscription_update_confirm",
      subscription_update_confirm: { subscription: sub, items: [{ price: "price_plus" }] },
    });
    // 同じプラン・解約の予約中は、ふつうの管理の画面
    await checkout("mini");
    stripe.subs.get(sub)!.cancel_at_period_end = true;
    await checkout("plus");
    expect(stripe.portals.slice(1).map((p) => p.flow_data)).toEqual([undefined, undefined]);
  });

  it("申し込みの画面を開いたまま iPhone で買ったら、あとの Web の分を返金して取り消す", async () => {
    const { url } = await checkout();
    buyOnIphone("plus");
    const r = stripe.pay(url);
    await handleStripeEvent(deps, stripe.completed(r));
    expect(stripe.refunded.size).toBe(1);
    expect(stripe.subs.get(r.subscription)!.status).toBe("canceled");
    expect(await status()).toMatchObject({ plan: "plus", subscriptions: [{ store: "app_store" }] });
    // 同じ知らせがもう一度届いても、何も変わらない
    await handleStripeEvent(deps, stripe.completed(r));
    expect(stripe.refunded.size).toBe(1);
  });

  it("返金のあと取り消しに失敗しても、送り直された知らせで取り消せる", async () => {
    const { url } = await checkout();
    buyOnIphone("plus");
    const r = stripe.pay(url);
    const cancel = stripe.subscriptions.cancel;
    stripe.subscriptions.cancel = async () => {
      throw new Error("通信エラー");
    };
    await expect(handleStripeEvent(deps, stripe.completed(r))).rejects.toThrow();
    stripe.subscriptions.cancel = cancel;
    await handleStripeEvent(deps, stripe.completed(r));
    expect(stripe.subs.get(r.subscription)!.status).toBe("canceled");
    expect(stripe.refunded.size).toBe(1);
  });

  it("iPhone の設定から契約し直して両方になったら、両方をアプリに知らせる（勝手には解約しない）", async () => {
    await buyOnWeb();
    buyOnIphone("plus");
    await refreshPlan(store, "u1", planOptions());
    expect((await status()).subscriptions.map((s) => s.store).sort()).toEqual(["app_store", "stripe"]);
  });
});

describe("解約・支払いの失敗・返金が、全端末に反映される", () => {
  it("解約：期間の終わりまで使え、終わると未加入になり、もう片方で買える", async () => {
    const sub = await buyOnWeb();
    stripe.subs.get(sub)!.cancel_at_period_end = true;
    await notify("customer.subscription.updated", sub);
    expect(await status()).toMatchObject({ plan: "plus", subscriptions: [{ willRenew: false }] });
    stripe.renew(sub, true);
    await notify("customer.subscription.deleted", sub);
    expect(await status()).toMatchObject({ plan: "none", subscriptions: [] });
  });

  it("解約の終わりの知らせが届かなくても、期限を過ぎたら聞き直して止まる", async () => {
    const sub = await buyOnWeb();
    stripe.subs.get(sub)!.cancel_at = Math.floor(stripe.now.getTime() / 1000) + 10 * 24 * 60 * 60;
    await notify("customer.subscription.updated", sub);
    later(11 * DAY);
    stripe.subs.get(sub)!.status = "canceled";
    expect((await status()).plan).toBe("none");
  });

  it("更新：知らせが届かなくても続けて使える", async () => {
    const sub = await buyOnWeb();
    stripe.renew(sub, true);
    later(DAY);
    expect(await status()).toMatchObject({ plan: "plus", subscriptions: [{ expiresAt: "2027-04-01T03:00:00.000Z" }] });
  });

  it("支払いの失敗：7日は使え、そのあと止まる。直せばすぐ戻る", async () => {
    const sub = await buyOnWeb();
    stripe.renew(sub, false);
    await notify("invoice.payment_failed", sub);
    expect(await status()).toMatchObject({ plan: "plus", subscriptions: [{ billingIssue: true, willRenew: true }] });
    later(8 * DAY);
    // 止まっても、引き落としのやり直しは続いているので、契約としては残る（ほかで買うと二重になる）
    expect(await status()).toMatchObject({ plan: "none", subscriptions: [{ store: "stripe", billingIssue: true }] });
    await checkout();
    expect(stripe.portals.at(-1)!.flow_data).toBeUndefined();
    stripe.payOverdue(sub);
    await notify("invoice.paid", sub);
    expect(await status()).toMatchObject({ plan: "plus", subscriptions: [{ billingIssue: false }] });
  });

  it("全額の返金：Stripe の契約も終わらせ、すぐに未加入にする", async () => {
    const sub = await buyOnWeb();
    await handleStripeEvent(deps, stripe.event("charge.refunded", stripe.charge(sub)));
    expect(stripe.subs.get(sub)!.status).toBe("canceled");
    expect((await status()).plan).toBe("none");
  });

  it("一部の返金・前の月の返金では、今の契約は続く", async () => {
    const sub = await buyOnWeb();
    const first = stripe.subs.get(sub)!.latest_invoice;
    await handleStripeEvent(deps, stripe.event("charge.refunded", stripe.charge(sub, first, false)));
    stripe.renew(sub, true);
    await handleStripeEvent(deps, stripe.event("charge.refunded", stripe.charge(sub, first)));
    expect((await status()).plan).toBe("plus");
  });

  it("カード会社への異議（チャージバック）が出たら止める", async () => {
    const sub = await buyOnWeb();
    await handleStripeEvent(deps, stripe.event("charge.dispute.created", { id: "dp_1", charge: "ch_1" }));
    expect(stripe.subs.get(sub)!.status).toBe("canceled");
    expect((await status()).plan).toBe("none");
  });

  it("App Store の返金：期限が残っていても未加入になり、Web で買える", async () => {
    buyOnIphone("plus");
    await refreshPlan(store, "u1", planOptions());
    expect((await status()).plan).toBe("plus");
    buyOnIphone("plus", { expires_date: iso(-1000), refunded_at: iso(-1000) });
    await refreshPlan(store, "u1", planOptions());
    expect(await status()).toMatchObject({ plan: "none", subscriptions: [] });
    expect(await reasonOf(checkout())).toBe("ok");
  });

  it("知らせの順番が入れ替わっても、今の Stripe の状態になる", async () => {
    const sub = await buyOnWeb();
    const old = { ...stripe.subs.get(sub)! };
    stripe.subs.get(sub)!.status = "canceled";
    await notify("customer.subscription.deleted", sub);
    await handleStripeEvent(deps, stripe.event("customer.subscription.updated", old));
    expect((await status()).plan).toBe("none");
  });

  it("本番でテストの知らせを、テストで本番の知らせを使わない", async () => {
    const sub = await buyOnWeb();
    await handleStripeEvent(deps, stripe.event("charge.refunded", stripe.charge(sub), false));
    expect(stripe.subs.get(sub)!.status).toBe("active");
  });

  it("Stripe が止まっていても、払っている人は使い続けられる", async () => {
    await buyOnWeb();
    later(2 * 60 * 60 * 1000);
    stripe.down = true;
    expect((await status()).plan).toBe("plus");
  });
});

describe("アカウントの削除", () => {
  it("Web の契約はすぐに終わる。2回目でも失敗しない", async () => {
    const sub = await buyOnWeb();
    const customer = (await store.getStripeCustomer("u1", true))!;
    await deleteStripeCustomer(stripe.client, customer);
    expect(stripe.subs.get(sub)!.status).toBe("canceled");
    await deleteStripeCustomer(stripe.client, customer);
    // 消したあとに届く知らせで、データを作り直さない
    users.clear();
    store.plans.clear();
    await notify("customer.subscription.deleted", sub);
    expect(store.plans.size).toBe(0);
  });

  it("消えたアカウントに契約が残っていたら、終わらせる", async () => {
    const sub = await buyOnWeb();
    users.clear();
    await notify("invoice.paid", sub);
    expect(stripe.subs.get(sub)!.status).toBe("canceled");
  });

  it("Stripe の画面で顧客だけを消したら、プランを読み直し、また申し込める", async () => {
    const sub = await buyOnWeb();
    await stripe.customers.del((await store.getStripeCustomer("u1", true))!);
    await notify("customer.subscription.deleted", sub);
    expect((await status()).plan).toBe("none");
    expect(await reasonOf(checkout())).toBe("ok");
  });
});

describe("契約の管理", () => {
  it("Web で契約したことがある人だけ開ける", async () => {
    expect(await reasonOf(createPortal(deps, "u1", { origin }))).toBe("no_subscription");
    await buyOnWeb();
    expect((await createPortal(deps, "u1", { origin })).url).toContain("billing.stripe.com");
    stripe.configs = [];
    expect(await reasonOf(createPortal(deps, "u1", { origin }))).toBe("portal");
  });
});

describe("App Store と Web を合わせる", () => {
  const now = new Date("2027-02-01T00:00:00Z");
  const web = (plan: "mini" | "plus", expiresAt: string): SubscriptionInfo => ({ store: "stripe", plan, expiresAt, willRenew: true, billingIssue: false });
  it("上のプランを採り、同じプランなら長いほうの期限", () => {
    expect(combinePlans({ plan: "mini", expiresAt: "2027-03-01T00:00:00Z" }, [web("plus", "2027-02-10T00:00:00Z")], now)).toEqual({
      plan: "plus",
      expiresAt: "2027-02-10T00:00:00Z",
    });
    expect(combinePlans({ plan: "plus", expiresAt: "2027-02-05T00:00:00Z" }, [web("plus", "2027-02-10T00:00:00.000Z")], now).expiresAt).toBe("2027-02-10T00:00:00.000Z");
    expect(combinePlans({ plan: "plus", expiresAt: null }, [web("plus", "2027-02-10T00:00:00Z")], now).expiresAt).toBeNull();
    expect(combinePlans({ plan: "none", expiresAt: null }, [web("plus", "2027-01-10T00:00:00Z")], now).plan).toBe("none");
  });

  it("RevenueCat の契約から、場所・更新するか・支払いの問題を読む", () => {
    const read = (subscriptions: Record<string, unknown>) => subscriptionsFromSubscriber({ subscriber: { subscriptions } }, now);
    expect(read({ neocalendar_ai_plus_monthly: { store: "app_store", expires_date: "2027-02-20T00:00:00Z" } })).toEqual([
      { store: "app_store", plan: "plus", expiresAt: "2027-02-20T00:00:00Z", willRenew: true, billingIssue: false },
    ]);
    // 終わったもの・返金したもの・知らない商品・手で付けた特典は、二重課金にならないので数えない
    expect(
      read({
        neocalendar_mini_monthly: { store: "app_store", expires_date: "2027-01-20T00:00:00Z", unsubscribe_detected_at: "2027-01-10T00:00:00Z" },
        neocalendar_ai_plus_monthly: { store: "app_store", expires_date: "2027-02-20T00:00:00Z", refunded_at: "2027-01-30T00:00:00Z" },
        other_monthly: { store: "app_store", expires_date: "2027-02-20T00:00:00Z" },
        rc_promo_plus_monthly: { store: "promotional", expires_date: "2027-02-20T00:00:00Z" },
      }),
    ).toEqual([]);
    expect(read(undefined as never)).toEqual([]);
  });

  it("更新が届くまでの1時間は続いているとみなす", () => {
    const s = web("plus", "2027-01-31T23:30:00Z");
    expect(isUsable(s, now)).toBe(true);
    expect(isLive({ ...s, willRenew: false }, now)).toBe(false);
  });
});
