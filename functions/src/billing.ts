import { timingSafeEqual } from "node:crypto";
import { PAID_PLANS, highestPlan, type PaidPlan, type Plan } from "./plans";
import type { PlanRecord, Store } from "./store/types";
import { RENEWAL_LAG_MS, isLive, isUsable, type BillingStore, type SubscriptionInfo } from "./subscriptions";

// 有料プラン。App Store の購入・解約・更新は RevenueCat が、Web（Stripe）の分は web-billing.ts が受け持ち、
// ここで1つにまとめて保存する（どちらで契約しても、すべての端末で同じプランになる）。
// アプリは RevenueCat の「アプリのユーザー ID」に Firebase の uid を使う（Purchases.logIn(uid)）。
// プランは、アプリの言うことを信じず、必ずサーバーから RevenueCat に問い合わせて決める。
// - 古くなったら（PLAN_TTL_MS）・期限を過ぎたら、AI を使うときに読み直す
// - RevenueCat の webhook（購入・更新・解約など）が届いたら、すぐ読み直す
// - アプリで購入・復元した直後は、aiRefreshPlan で読み直す

/** 保存したプランを信じてよい時間。これを過ぎたら RevenueCat に問い合わせ直す */
export const PLAN_TTL_MS = 60 * 60 * 1000;
/** 「未加入」を信じてよい時間。購入・更新の反映が遅れても、払っている人を長く止めないように短くする */
export const NONE_TTL_MS = 5 * 60 * 1000;
/** App Store が、失敗した更新の引き落としをやり直す期間。このあいだは、ほかの場所で買うと二重課金になりうる */
export const STORE_RETRY_MS = 60 * 24 * 60 * 60 * 1000;
/** RevenueCat に届かないとき、最後に確かめたプランを期限のあとも使える時間（障害で、払っている人を止めない） */
export const OUTAGE_GRACE_MS = 3 * 24 * 60 * 60 * 1000;

const API = "https://api.revenuecat.com/v1/subscribers/";

export class BillingNotConfiguredError extends Error {
  constructor() {
    super("プランを確認できませんでした（RevenueCat の設定が必要です）");
  }
}

/** 加入しているかどうか分からない（RevenueCat に届かず、保存したプランも無い）。「未加入」とは言わない */
export class PlanUnknownError extends Error {
  constructor() {
    super("プランを確認できませんでした。時間をおいてもう一度お試しください");
  }
}

export type FetchLike = (url: string, init: { method?: string; headers: Record<string, string> }) => Promise<{ ok: boolean; status: number; json(): Promise<unknown> }>;

type Entitlement = { expires_date?: string | null; grace_period_expires_date?: string | null; product_identifier?: string };
type Subscription = {
  store?: string;
  expires_date?: string | null;
  grace_period_expires_date?: string | null;
  unsubscribe_detected_at?: string | null;
  refunded_at?: string | null;
  billing_issues_detected_at?: string | null;
};

const latest = (...dates: (string | null | undefined)[]) =>
  dates
    .filter((d): d is string => typeof d === "string")
    .sort((a, b) => new Date(a).getTime() - new Date(b).getTime())
    .at(-1) ?? null;

const STORES: Record<string, BillingStore> = { app_store: "app_store", mac_app_store: "app_store", play_store: "play_store" };

/** 商品 ID（neocalendar_ai_plus_monthly など）から、プランを決める。アプリの planForIds と同じ決まり */
function planOfProduct(id: string): PaidPlan | null {
  const parts = id.toLowerCase().split(/[._\-:]/);
  return PAID_PLANS.find((p) => parts.includes(p)) ?? null;
}

/** RevenueCat の返事から、まだ続いている App Store・Google Play の契約を取り出す */
export function subscriptionsFromSubscriber(body: unknown, now: Date): SubscriptionInfo[] {
  const all = (body as { subscriber?: { subscriptions?: Record<string, Subscription> } })?.subscriber?.subscriptions ?? {};
  const out: SubscriptionInfo[] = [];
  for (const [id, s] of Object.entries(all)) {
    const store = STORES[s?.store ?? ""];
    const plan = planOfProduct(id);
    const expiresAt = latest(s?.expires_date, s?.grace_period_expires_date);
    if (!store || !plan || !expiresAt || s.refunded_at) continue;
    const info: SubscriptionInfo = {
      store,
      plan,
      expiresAt,
      willRenew: !s.unsubscribe_detected_at,
      billingIssue: Boolean(s.billing_issues_detected_at),
    };
    const retrying = new Date(expiresAt).getTime() + STORE_RETRY_MS > now.getTime();
    if (isUsable(info, now) || (retrying && isLive(info, now))) out.push(info);
  }
  return out;
}

/** RevenueCat の返事から、今有効なエンタイトルメント（= プラン）を選ぶ */
export function planFromSubscriber(body: unknown, now: Date): { plan: Plan; expiresAt: string | null } {
  const entitlements = ((body as { subscriber?: { entitlements?: Record<string, Entitlement> } })?.subscriber?.entitlements ?? {}) as Record<
    string,
    Entitlement
  >;
  const subscriptions = ((body as { subscriber?: { subscriptions?: Record<string, Subscription> } })?.subscriber?.subscriptions ?? {}) as Record<
    string,
    Subscription
  >;
  const active = new Map<string, string | null>();
  for (const [id, e] of Object.entries(entitlements)) {
    // 期限は、猶予期間（支払いの失敗をやり直している間）があればそちらまで
    const until = latest(e?.expires_date, e?.grace_period_expires_date);
    // expires_date が null は買い切り（期限なし）
    // 自動更新のままなら、更新が届くまでの少しの間も有効とみなす（期限は延ばさないので、次に使うときに読み直す）
    const sub = e?.product_identifier ? subscriptions[e.product_identifier] : undefined;
    const lag = sub && !sub.unsubscribe_detected_at && !sub.refunded_at ? RENEWAL_LAG_MS : 0;
    if (e?.expires_date === null || (until && new Date(until).getTime() + lag > now.getTime())) active.set(id, e?.expires_date === null ? null : until);
  }
  const plan = highestPlan(active.keys());
  return { plan, expiresAt: plan === "none" ? null : (active.get(plan) ?? null) };
}

export type PlanOptions = {
  apiKey: string | undefined;
  now?: Date;
  fetch?: FetchLike;
  /** Web（Stripe）の契約を読む。Web で売っていないあいだは渡さない */
  webSubscriptions?: (userId: string) => Promise<SubscriptionInfo[]>;
};

/** App Store（RevenueCat）と Web（Stripe）のプランを合わせる。上のプランを採り、同じプランなら長く使えるほうの期限にする */
export function combinePlans(
  app: { plan: Plan; expiresAt: string | null },
  web: SubscriptionInfo[],
  now: Date,
): { plan: Plan; expiresAt: string | null } {
  const active = web.filter((s) => isUsable(s, now));
  const plan = highestPlan([app.plan, ...active.map((s) => s.plan)]);
  if (plan === "none") return { plan, expiresAt: null };
  const until = active.filter((s) => s.plan === plan).map((s) => s.expiresAt);
  if (app.plan === plan) until.push(app.expiresAt);
  return { plan, expiresAt: until.includes(null) ? null : latest(...until) };
}

/** App Store（RevenueCat）と Web（Stripe）に問い合わせてプランを決め、保存する。どちらかに届かなければエラーにする */
export async function refreshPlan(store: Store, userId: string, opts: PlanOptions): Promise<PlanRecord> {
  if (!opts.apiKey) throw new BillingNotConfiguredError();
  const now = opts.now ?? new Date();
  const doFetch = opts.fetch ?? (fetch as unknown as FetchLike);
  const [body, web] = await Promise.all([
    doFetch(API + encodeURIComponent(userId), {
      headers: { Authorization: `Bearer ${opts.apiKey}`, Accept: "application/json" },
    }).then((res) => {
      if (!res.ok) throw new Error(`RevenueCat から読めませんでした（${res.status}）`);
      return res.json();
    }),
    opts.webSubscriptions?.(userId) ?? [],
  ]);
  const { plan, expiresAt } = combinePlans(planFromSubscriber(body, now), web, now);
  const record: PlanRecord = {
    plan,
    expiresAt,
    checkedAt: now.toISOString(),
    subscriptions: [...subscriptionsFromSubscriber(body, now), ...web],
  };
  await store.setPlan(userId, record);
  return record;
}

/**
 * アカウントを消したとき、RevenueCat のユーザーも消す。
 * 残しておくと、消したアカウントが購入の持ち主のままになり、作り直したアカウントで「購入を復元」できない
 * （ストアの定期購入は止まらない。解約は本人がストアで行う）
 */
export async function deleteSubscriber(userId: string, opts: { apiKey: string | undefined; fetch?: FetchLike }): Promise<void> {
  if (!opts.apiKey) throw new BillingNotConfiguredError();
  const doFetch = opts.fetch ?? (fetch as unknown as FetchLike);
  const res = await doFetch(API + encodeURIComponent(userId), {
    method: "DELETE",
    headers: { Authorization: `Bearer ${opts.apiKey}`, Accept: "application/json" },
  });
  // 一度も購入の画面を開いていない人は、RevenueCat にいない（404）
  if (!res.ok && res.status !== 404) throw new Error(`RevenueCat から消せませんでした（${res.status}）`);
}

/** 保存したプランが古い・期限を過ぎていれば、読み直す必要がある */
export function isStale(record: PlanRecord | null, now: Date): boolean {
  // 契約の一覧を保存していなかったころのものは、読み直す
  if (!record?.subscriptions) return true;
  const ttl = record.plan === "none" ? NONE_TTL_MS : PLAN_TTL_MS;
  if (now.getTime() - new Date(record.checkedAt).getTime() > ttl) return true;
  return record.plan !== "none" && record.expiresAt !== null && new Date(record.expiresAt) <= now;
}

/**
 * 今のプラン。保存したものが新しければそれを使い、古ければ RevenueCat に問い合わせる。
 * 問い合わせに失敗したときは、保存したものを使う（RevenueCat の障害で止まらないように。期限のあとも OUTAGE_GRACE_MS まで）。
 * 分からないときは「未加入」とせず、PlanUnknownError にする（購入が消えたように見せない）
 */
export async function currentPlan(
  store: Store,
  userId: string,
  opts: PlanOptions,
): Promise<Plan> {
  const now = opts.now ?? new Date();
  const saved = await store.getPlan(userId);
  if (!isStale(saved, now)) return saved!.plan;
  try {
    return (await refreshPlan(store, userId, { ...opts, now })).plan;
  } catch (err) {
    console.error("プランを確認できませんでした", err);
    if (saved && (saved.plan === "none" || saved.expiresAt === null || new Date(saved.expiresAt).getTime() + OUTAGE_GRACE_MS > now.getTime())) {
      return saved.plan;
    }
    throw new PlanUnknownError();
  }
}

/** webhook の Authorization ヘッダーが、RevenueCat の管理画面で決めた値と同じか */
export function verifyWebhookAuth(header: string | undefined, secret: string | undefined): boolean {
  if (!secret || !header) return false;
  const expected = Buffer.from(secret);
  // 「Bearer xxx」でも「xxx」でも受け付ける（管理画面の書き方によるため）
  const candidates = [header, header.replace(/^Bearer\s+/i, "")].map((h) => Buffer.from(h));
  return candidates.some((c) => c.length === expected.length && timingSafeEqual(c, expected));
}

/** webhook のイベントから、プランを読み直すユーザー ID を取り出す（匿名の ID は除く。多すぎるものは切る） */
export function userIdsFromEvent(body: unknown): string[] {
  const event = (body as { event?: Record<string, unknown> })?.event ?? {};
  const ids = new Set<string>();
  const add = (v: unknown) => {
    if (typeof v === "string" && v && !v.startsWith("$RCAnonymousID:") && v.length <= 128 && !v.includes("/")) ids.add(v);
  };
  add(event.app_user_id);
  add(event.original_app_user_id);
  for (const key of ["transferred_from", "transferred_to", "aliases"]) {
    const list = event[key];
    if (Array.isArray(list)) list.forEach(add);
  }
  return [...ids].slice(0, 10);
}

/** エンタイトルメントの ID（= プランの ID）。RevenueCat の管理画面でこの名前で作る */
export const ENTITLEMENT_IDS = PAID_PLANS;
