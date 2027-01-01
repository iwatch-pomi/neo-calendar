import { randomUUID } from "node:crypto";
import type Stripe from "stripe";
import { PAID_PLANS, PLANS, type PaidPlan } from "./plans";
import type { PlanRecord, Store } from "./store/types";
import { CHECKOUT_MINUTES, PAYMENT_GRACE_DAYS, PRICE_KEYS, WEB_ORIGINS } from "./stripe-config";
import { isLive, type BillingStore, type SubscriptionInfo } from "./subscriptions";

// Web 版の有料プラン（Stripe）。
//
// 二重課金を防ぐ決まり：
// 1. 申し込みの前に、サーバーが App Store と Stripe の両方を見る。どちらかの契約が続いていれば申し込ませない
// 2. 申し込みの画面は、1人に同時に1つだけ（新しく開いたら、前のものは無効にする）
// 3. それでも重なったとき（申し込みの画面を開いたまま iPhone で買ったなど）は、あとの Web の分を返金して取り消す
//
// プランは、Stripe の知らせ（webhook）の中身を信じて決めるのではなく、知らせが来たら Stripe に問い合わせ直して決める。
// 知らせが前後しても、二重に届いても、同じ結果になる。

const DAY_MS = 24 * 60 * 60 * 1000;

export class WebBillingError extends Error {
  constructor(
    readonly code: "failed-precondition" | "invalid-argument" | "permission-denied" | "aborted" | "internal",
    message: string,
    readonly reason: string,
  ) {
    super(message);
  }
}

export type WebBillingDeps = {
  store: Store;
  stripe: Stripe;
  /** 本番の鍵か（sk_live_…）。テストの鍵で作った顧客は、本番では使わない */
  livemode: boolean;
  /** App Store と Stripe の両方に問い合わせて、プランを決め直す（どちらかに届かなければエラーになる） */
  refresh: (uid: string) => Promise<PlanRecord>;
  now?: Date;
};

export const isLiveKey = (key: string) => /^(sk|rk)_live_/.test(key);

/** この人が Web で購入できるか。テスト用の鍵のあいだは、決めた人だけ（テスト用のカードで、だれでも加入できてしまうため） */
export async function webPurchaseAllowed(deps: Pick<WebBillingDeps, "store" | "livemode">, uid: string): Promise<boolean> {
  return deps.livemode || (await deps.store.isWebPurchaseTester(uid));
}

const isMissing = (err: unknown) => (err as { code?: string })?.code === "resource_missing";
const idOf = (v: string | { id: string } | null | undefined): string | null => (typeof v === "string" ? v : (v?.id ?? null));

function planOfPrice(price: Stripe.Price | undefined): PaidPlan | null {
  const plan = price?.metadata?.plan;
  if (PAID_PLANS.includes(plan as PaidPlan)) return plan as PaidPlan;
  return PAID_PLANS.find((p) => PRICE_KEYS[p] === price?.lookup_key) ?? null;
}

/** 契約が続いている状態。incomplete（最初の支払いが済んでいない）と終わったものは数えない */
const LIVE_STATUSES = ["active", "trialing", "past_due", "unpaid"];

/** Stripe の契約を、共通の形にする。続いていない契約・ラボカレのプランでないものは null */
export function toSubscriptionInfo(sub: Stripe.Subscription): SubscriptionInfo | null {
  const item = sub.items.data[0];
  const plan = planOfPrice(item?.price);
  if (!plan || !item || !LIVE_STATUSES.includes(sub.status)) return null;
  const billingIssue = sub.status === "past_due" || sub.status === "unpaid";
  // 支払いに失敗していても、Stripe の期間は次の月に進んでいる。払っていない月を使えないよう、期間の始まりから数える
  let until = billingIssue ? item.current_period_start * 1000 + PAYMENT_GRACE_DAYS * DAY_MS : item.current_period_end * 1000;
  if (sub.cancel_at) until = Math.min(until, sub.cancel_at * 1000);
  return {
    store: "stripe",
    plan,
    expiresAt: new Date(until).toISOString(),
    willRenew: !sub.cancel_at_period_end && !sub.cancel_at,
    billingIssue,
  };
}

async function liveSubscriptions(stripe: Stripe, customer: string): Promise<Stripe.Subscription[]> {
  try {
    // 終わった契約（canceled）は、はじめから含まれない
    const list = await stripe.subscriptions.list({ customer, limit: 100 });
    return list.data.filter((s) => toSubscriptionInfo(s) !== null);
  } catch (err) {
    if (isMissing(err)) return [];
    throw err;
  }
}

/** この人の Stripe の契約（billing.ts の refreshPlan が、App Store の分と合わせて使う） */
export async function readStripeSubscriptions(
  deps: Pick<WebBillingDeps, "store" | "stripe" | "livemode">,
  uid: string,
): Promise<SubscriptionInfo[]> {
  const customer = await deps.store.getStripeCustomer(uid, deps.livemode);
  if (!customer) return [];
  return (await liveSubscriptions(deps.stripe, customer)).map((s) => toSubscriptionInfo(s)!);
}

// ---------- 申し込み・変更・管理 ----------

export const storeLabel: Record<BillingStore, string> = {
  app_store: "App Store（iPhone）",
  play_store: "Google Play",
  stripe: "Web",
};

function originOf(value: unknown): string {
  if (typeof value === "string" && WEB_ORIGINS.includes(value)) return value;
  throw new WebBillingError("invalid-argument", "このページからは申し込めません", "origin");
}

function planOf(value: unknown): PaidPlan {
  if (PAID_PLANS.includes(value as PaidPlan)) return value as PaidPlan;
  throw new WebBillingError("invalid-argument", "プランを選び直してください", "plan");
}

async function customerFor(deps: WebBillingDeps, uid: string, email: string | undefined): Promise<string> {
  const saved = await deps.store.getStripeCustomer(uid, deps.livemode);
  if (saved) {
    const found = await deps.stripe.customers.retrieve(saved).catch((err) => {
      if (isMissing(err)) return null;
      throw err;
    });
    // Stripe の画面で顧客を消していたら、作り直す
    if (found && !found.deleted) return saved;
  }
  // Apple の「メールを非公開」のアドレスには、Stripe からのメールが届かない。申し込みの画面で入れてもらう
  const usable = email && !email.endsWith("@privaterelay.appleid.com") ? email : undefined;
  const customer = await deps.stripe.customers.create({
    ...(usable ? { email: usable } : {}),
    metadata: { uid },
    preferred_locales: ["ja"],
  });
  await deps.store.setStripeCustomer(uid, customer.id, deps.livemode);
  return customer.id;
}

async function priceFor(stripe: Stripe, plan: PaidPlan): Promise<Stripe.Price> {
  const price = (await stripe.prices.list({ lookup_keys: [PRICE_KEYS[plan]], active: true, limit: 1 })).data[0];
  // 画面に出す値段と、Stripe で請求する値段が違うまま売らない
  if (!price || price.currency !== "jpy" || price.unit_amount !== PLANS[plan].priceYen) {
    console.error(`Stripe の価格が、画面の値段と合いません（${PRICE_KEYS[plan]}）`);
    throw new WebBillingError("internal", "ただいま Web では申し込めません。時間をおいてお試しください", "price");
  }
  return price;
}

async function expireOpenSessions(stripe: Stripe, customer: string): Promise<void> {
  const open = await stripe.checkout.sessions.list({ customer, status: "open", limit: 100 });
  for (const s of open.data) {
    // ちょうど払い終わったものは無効にできない。このあとの契約の確認で見つかる
    await stripe.checkout.sessions.expire(s.id).catch((err) => console.warn("申し込みの画面を無効にできませんでした", err?.code));
  }
}

/** Stripe の「契約の管理」の設定（scripts/stripe-setup.mjs が作る） */
async function portalConfiguration(stripe: Stripe): Promise<string> {
  const list = await stripe.billingPortal.configurations.list({ active: true, limit: 100 });
  const found = list.data.find((c) => c.metadata?.app === "labcale");
  if (!found) {
    console.error("Stripe の契約の管理の画面が、まだ用意されていません（scripts/stripe-setup.mjs）");
    throw new WebBillingError("internal", "契約の管理の画面を開けませんでした。時間をおいてお試しください", "portal");
  }
  return found.id;
}

/** 契約の管理（解約・カードの変更・領収書）の画面の URL */
export async function createPortal(deps: WebBillingDeps, uid: string, input: unknown): Promise<{ url: string }> {
  const origin = originOf((input as { origin?: unknown })?.origin);
  const customer = await deps.store.getStripeCustomer(uid, deps.livemode);
  if (!customer) throw new WebBillingError("failed-precondition", "Web での契約はありません", "no_subscription");
  const session = await deps.stripe.billingPortal.sessions.create({
    customer,
    configuration: await portalConfiguration(deps.stripe),
    locale: "ja",
    return_url: `${origin}/?purchase=return`,
  });
  return { url: session.url };
}

/** 申し込みの画面（新しい契約）か、プランの変更を確かめる画面の URL */
export async function createCheckout(deps: WebBillingDeps, user: { uid: string; email?: string }, input: unknown): Promise<{ url: string }> {
  const { store, stripe } = deps;
  const origin = originOf((input as { origin?: unknown })?.origin);
  const plan = planOf((input as { plan?: unknown })?.plan);
  if (!(await webPurchaseAllowed(deps, user.uid))) {
    throw new WebBillingError("permission-denied", "Web での申し込みは準備中です", "not_available");
  }
  const token = randomUUID();
  if (!(await store.acquireBillingLock(user.uid, token, 60))) {
    throw new WebBillingError("aborted", "申し込みの準備中です。少し待ってからもう一度お試しください", "busy");
  }
  try {
    const price = await priceFor(stripe, plan);
    const customer = await customerFor(deps, user.uid, user.email);
    // 先に前の申し込みの画面を無効にしてから、契約を確かめる（逆だと、確かめたあとに前の画面で払える）
    await expireOpenSessions(stripe, customer);
    const now = deps.now ?? new Date();
    const live = (await deps.refresh(user.uid)).subscriptions?.filter((s) => isLive(s, now)) ?? [];
    const other = live.find((s) => s.store !== "stripe");
    if (other) {
      throw new WebBillingError(
        "failed-precondition",
        `${storeLabel[other.store]} で契約中です。二重に請求されないよう、Web では申し込めません`,
        "subscribed_elsewhere",
      );
    }
    const mine = (await liveSubscriptions(stripe, customer))[0];
    if (mine) return await changePlan(deps, user.uid, mine, price, plan, origin);

    const session = await stripe.checkout.sessions.create(
      {
        mode: "subscription",
        customer,
        client_reference_id: user.uid,
        line_items: [{ price: price.id, quantity: 1 }],
        // すぐに結果が分かるカード（Apple Pay・Google Pay を含む）だけにする。コンビニ払いなどは、払うまで契約が決まらない
        allowed_payment_method_types: ["card"],
        adaptive_pricing: { enabled: false },
        locale: "ja",
        expires_at: Math.floor(now.getTime() / 1000) + CHECKOUT_MINUTES * 60,
        metadata: { uid: user.uid, plan },
        subscription_data: { metadata: { uid: user.uid } },
        success_url: `${origin}/?purchase=done`,
        cancel_url: `${origin}/?purchase=cancelled`,
        custom_text: {
          submit: {
            message:
              "1か月ごとに自動で更新され、同じ金額が請求されます。解約は、ラボカレの「設定」→「有料プラン」→「契約を管理」からいつでもできます。解約しても、支払い済みの期間の終わりまで使えます。",
          },
        },
      },
      { idempotencyKey: `checkout-${token}` },
    );
    if (!session.url) throw new Error("Stripe の申し込みの画面の URL がありません");
    return { url: session.url };
  } finally {
    await store.releaseBillingLock(user.uid, token).catch((err) => console.error("申し込みの鍵を返せませんでした", err));
  }
}

async function changePlan(
  deps: WebBillingDeps,
  uid: string,
  sub: Stripe.Subscription,
  price: Stripe.Price,
  plan: PaidPlan,
  origin: string,
): Promise<{ url: string }> {
  const info = toSubscriptionInfo(sub)!;
  const item = sub.items.data[0]!;
  // 解約の予約中・支払いに失敗しているときは、まずそちらを直してもらう。同じプランなら変えるものがない
  if (!info.willRenew || info.billingIssue || info.plan === plan) return createPortal(deps, uid, { origin });
  const back = `${origin}/?purchase=return`;
  const session = await deps.stripe.billingPortal.sessions.create({
    customer: idOf(sub.customer)!,
    configuration: await portalConfiguration(deps.stripe),
    locale: "ja",
    return_url: back,
    // 差額を Stripe の画面で確かめてから変更する
    flow_data: {
      type: "subscription_update_confirm",
      subscription_update_confirm: { subscription: sub.id, items: [{ id: item.id, price: price.id, quantity: 1 }] },
      after_completion: { type: "redirect", redirect: { return_url: back } },
    },
  });
  return { url: session.url };
}

// ---------- Stripe からの知らせ ----------

/** 受け取る知らせ（scripts/stripe-setup.mjs でも同じものを登録する） */
export const WEBHOOK_EVENTS = [
  "checkout.session.completed",
  "customer.subscription.created",
  "customer.subscription.updated",
  "customer.subscription.deleted",
  "invoice.paid",
  "invoice.payment_failed",
  "charge.refunded",
  "charge.dispute.created",
] as const;

async function refundInvoice(stripe: Stripe, invoice: string, key: string): Promise<void> {
  const payments = await stripe.invoicePayments.list({ invoice, status: "paid", limit: 10 });
  for (const p of payments.data) {
    const intent = idOf(p.payment.payment_intent);
    if (!intent) continue;
    try {
      await stripe.refunds.create({ payment_intent: intent, reason: "duplicate" }, { idempotencyKey: `${key}-${intent}` });
    } catch (err) {
      if ((err as { code?: string })?.code !== "charge_already_refunded") throw err;
    }
  }
}

async function cancelNow(stripe: Stripe, id: string): Promise<void> {
  const sub = await stripe.subscriptions.retrieve(id);
  if (sub.status !== "canceled" && sub.status !== "incomplete_expired") await stripe.subscriptions.cancel(id);
}

/**
 * 申し込みが終わったとき、ほかの契約と重なっていれば、今の申し込みを返金して取り消す（最後の守り）。
 * 申し込みの前にも確かめているので、ふつうは起きない
 */
async function undoIfDuplicate(deps: WebBillingDeps, uid: string, customer: string, subscription: string): Promise<boolean> {
  const { stripe } = deps;
  const now = deps.now ?? new Date();
  const record = await deps.refresh(uid);
  const stripeSubs = await liveSubscriptions(stripe, customer);
  const sub = stripeSubs.find((s) => s.id === subscription);
  if (!sub) return false;
  const elsewhere = (record.subscriptions ?? []).some((s) => s.store !== "stripe" && isLive(s, now));
  // Stripe の中で重なったときは、先に始まったほうを残す
  const earlier = stripeSubs.some((s) => s.id !== sub.id && (s.created < sub.created || (s.created === sub.created && s.id < sub.id)));
  if (!elsewhere && !earlier) return false;
  console.warn(`二重の契約になるため、Web の申し込みを返金して取り消します（${sub.id}）`);
  const invoice = idOf(sub.latest_invoice);
  if (invoice) await refundInvoice(stripe, invoice, `duplicate-${sub.id}`);
  await cancelNow(stripe, sub.id);
  return true;
}

/** 全額を返金した・支払いに異議が出た請求が、今の契約のものなら、契約も終わらせる（返金だけでは Stripe の契約は続く） */
async function cancelRefunded(stripe: Stripe, charge: Stripe.Charge): Promise<void> {
  const intent = idOf(charge.payment_intent);
  if (!intent) return;
  const payment = (await stripe.invoicePayments.list({ payment: { type: "payment_intent", payment_intent: intent }, limit: 1 })).data[0];
  const invoiceId = idOf(payment?.invoice as string | { id: string } | undefined);
  if (!invoiceId) return;
  const invoice = await stripe.invoices.retrieve(invoiceId);
  const subId = idOf(invoice.parent?.subscription_details?.subscription);
  if (!subId) return;
  const sub = await stripe.subscriptions.retrieve(subId);
  // 前の月の分だけを返金したときは、今の契約はそのまま
  if (idOf(sub.latest_invoice) === invoiceId) await cancelNow(stripe, subId);
}

/** 署名を確かめた知らせを処理する。失敗したらエラーにする（Stripe が送り直す） */
export async function handleStripeEvent(
  deps: WebBillingDeps & { userExists: (uid: string) => Promise<boolean> },
  event: Stripe.Event,
): Promise<void> {
  const { stripe } = deps;
  if (!(WEBHOOK_EVENTS as readonly string[]).includes(event.type)) return;
  // テストの知らせで本番を、本番の知らせでテストを動かさない
  if (event.livemode !== deps.livemode) return;

  const object = event.data.object as unknown as { id: string; customer?: string | { id: string } | null; charge?: string | { id: string }; metadata?: Record<string, string> | null };
  let customerId = idOf(object.customer);
  let charge: Stripe.Charge | null = null;
  if (event.type === "charge.dispute.created") charge = await stripe.charges.retrieve(idOf(object.charge)!);
  if (event.type === "charge.refunded") charge = event.data.object;
  customerId ??= idOf(charge?.customer);
  if (!customerId) return;

  const customer = await stripe.customers.retrieve(customerId).catch((err) => {
    if (isMissing(err)) return null;
    throw err;
  });
  if (!customer || customer.deleted) {
    // アカウントを消すと、顧客も消える。Stripe の画面で顧客だけを消したときは、プランを読み直す
    const owner = object.metadata?.uid;
    if (owner && (await deps.userExists(owner))) await deps.refresh(owner);
    return;
  }
  const uid = customer.metadata?.uid;
  if (!uid) return;
  if (!(await deps.userExists(uid))) {
    // 申し込みの途中でアカウントが消えた。請求だけが続かないようにする
    await stripe.customers.del(customerId);
    return;
  }

  if (event.type === "charge.dispute.created" || (event.type === "charge.refunded" && charge?.refunded)) {
    await cancelRefunded(stripe, charge!);
  }
  if (event.type === "checkout.session.completed") {
    const subscription = idOf(event.data.object.subscription);
    if (subscription) await undoIfDuplicate(deps, uid, customerId, subscription);
  }
  await deps.refresh(uid);
}

/** アカウントを消したとき、Web の契約も終わらせる（顧客を消すと、契約はすぐに終わり、次から請求されない） */
export async function deleteStripeCustomer(stripe: Stripe, customer: string): Promise<void> {
  try {
    await stripe.customers.del(customer);
  } catch (err) {
    if (!isMissing(err)) throw err;
  }
}
