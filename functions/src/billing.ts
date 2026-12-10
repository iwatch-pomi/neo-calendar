import { timingSafeEqual } from "node:crypto";
import { PAID_PLANS, highestPlan, type Plan } from "./plans";
import type { PlanRecord, Store } from "./store/types";

// AIアシスタントのプラン（App Store のサブスクリプション）。購入・解約・更新は RevenueCat が管理する。
// アプリは RevenueCat の「アプリのユーザー ID」に Firebase の uid を使う（Purchases.logIn(uid)）。
// プランは、アプリの言うことを信じず、必ずサーバーから RevenueCat に問い合わせて決める。
// - 古くなったら（PLAN_TTL_MS）・期限を過ぎたら、AI を使うときに読み直す
// - RevenueCat の webhook（購入・更新・解約など）が届いたら、すぐ読み直す
// - アプリで購入・復元した直後は、aiRefreshPlan で読み直す

/** 保存したプランを信じてよい時間。これを過ぎたら RevenueCat に問い合わせ直す */
export const PLAN_TTL_MS = 60 * 60 * 1000;

const API = "https://api.revenuecat.com/v1/subscribers/";

export class BillingNotConfiguredError extends Error {
  constructor() {
    super("プランを確認できませんでした（RevenueCat の設定が必要です）");
  }
}

export type FetchLike = (url: string, init: { headers: Record<string, string> }) => Promise<{ ok: boolean; status: number; json(): Promise<unknown> }>;

type Entitlement = { expires_date?: string | null; grace_period_expires_date?: string | null };

/** RevenueCat の返事から、今有効なエンタイトルメント（= プラン）を選ぶ */
export function planFromSubscriber(body: unknown, now: Date): { plan: Plan; expiresAt: string | null } {
  const entitlements = ((body as { subscriber?: { entitlements?: Record<string, Entitlement> } })?.subscriber?.entitlements ?? {}) as Record<
    string,
    Entitlement
  >;
  const active = new Map<string, string | null>();
  for (const [id, e] of Object.entries(entitlements)) {
    // 期限は、猶予期間（支払いの失敗をやり直している間）があればそちらまで
    const until = [e?.expires_date, e?.grace_period_expires_date].filter((d): d is string => typeof d === "string").sort().at(-1) ?? null;
    // expires_date が null は買い切り（期限なし）
    if (e?.expires_date === null || (until && new Date(until) > now)) active.set(id, e?.expires_date === null ? null : until);
  }
  const plan = highestPlan(active.keys());
  return { plan, expiresAt: plan === "none" ? null : (active.get(plan) ?? null) };
}

/** RevenueCat に問い合わせてプランを決め、保存する */
export async function refreshPlan(
  store: Store,
  userId: string,
  opts: { apiKey: string | undefined; now?: Date; fetch?: FetchLike },
): Promise<PlanRecord> {
  if (!opts.apiKey) throw new BillingNotConfiguredError();
  const now = opts.now ?? new Date();
  const doFetch = opts.fetch ?? (fetch as unknown as FetchLike);
  const res = await doFetch(API + encodeURIComponent(userId), {
    headers: { Authorization: `Bearer ${opts.apiKey}`, Accept: "application/json" },
  });
  if (!res.ok) throw new Error(`RevenueCat から読めませんでした（${res.status}）`);
  const { plan, expiresAt } = planFromSubscriber(await res.json(), now);
  const record: PlanRecord = { plan, expiresAt, checkedAt: now.toISOString() };
  await store.setPlan(userId, record);
  return record;
}

/** 保存したプランが古い・期限を過ぎていれば、読み直す必要がある */
export function isStale(record: PlanRecord | null, now: Date): boolean {
  if (!record) return true;
  if (now.getTime() - new Date(record.checkedAt).getTime() > PLAN_TTL_MS) return true;
  return record.plan !== "none" && record.expiresAt !== null && new Date(record.expiresAt) <= now;
}

/**
 * 今のプラン。保存したものが新しければそれを使い、古ければ RevenueCat に問い合わせる。
 * 問い合わせに失敗したときは、保存したものがあり期限内ならそれを使う（RevenueCat の障害で AI が止まらないように）
 */
export async function currentPlan(
  store: Store,
  userId: string,
  opts: { apiKey: string | undefined; now?: Date; fetch?: FetchLike },
): Promise<Plan> {
  const now = opts.now ?? new Date();
  const saved = await store.getPlan(userId);
  if (!isStale(saved, now)) return saved!.plan;
  try {
    return (await refreshPlan(store, userId, { ...opts, now })).plan;
  } catch (err) {
    console.error("プランを確認できませんでした", err);
    if (saved && saved.plan !== "none" && (saved.expiresAt === null || new Date(saved.expiresAt) > now)) return saved.plan;
    return "none";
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
