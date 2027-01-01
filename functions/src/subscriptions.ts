import type { PaidPlan } from "./plans";

// 契約（サブスクリプション）の共通の形。App Store（RevenueCat）と Web（Stripe）の契約を、同じ形にそろえて
// 1か所（aiAccounts/{uid}）に保存する。どの端末も、ここから返る同じ答えを見る。

/** 契約した場所 */
export type BillingStore = "app_store" | "play_store" | "stripe";

export type SubscriptionInfo = {
  store: BillingStore;
  plan: PaidPlan;
  /** この契約で使える期限（支払いに失敗しているときは、猶予の終わり） */
  expiresAt: string | null;
  /** 次も自動で更新されるか（解約の手続きをしたら false） */
  willRenew: boolean;
  /** 更新の支払いに失敗していて、ストアが引き落としをやり直している */
  billingIssue: boolean;
};

/** 更新日を過ぎても、更新が届くまで使えるようにしておく時間（解約・返金した人は除く） */
export const RENEWAL_LAG_MS = 60 * 60 * 1000;

/** 今この契約で、有料の機能を使えるか */
export function isUsable(sub: SubscriptionInfo, now: Date): boolean {
  if (sub.expiresAt === null) return true;
  const lag = sub.willRenew && !sub.billingIssue ? RENEWAL_LAG_MS : 0;
  return new Date(sub.expiresAt).getTime() + lag > now.getTime();
}

/**
 * 契約がまだ続いているか（= ほかの場所で買うと二重課金になりうるか）。
 * 使えなくなっていても、ストアが引き落としをやり直しているあいだは「続いている」。
 * やり直しが成功すると、そちらの請求も生き返るため。
 */
export function isLive(sub: SubscriptionInfo, now: Date): boolean {
  return isUsable(sub, now) || (sub.billingIssue && sub.willRenew);
}
