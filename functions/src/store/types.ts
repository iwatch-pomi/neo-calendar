import type { Plan } from "../plans";
import type { SubscriptionInfo } from "../subscriptions";
import type { Theme } from "../theme";
import type { ChatMessage } from "../types";

/** 結果カードの1件（チャット履歴に一緒に保存する） */
export type StoredChange = { id: string; kind: "create" | "update" | "delete"; title: string; start: string; end: string };

/** AI で作った「AIのおすすめ」の1件 */
export type Suggestion = { id: string; icon: "calendar" | "bulb" | "leaf"; text: string; prompt: string };

/** 保存するAIブリーフ。日付と口調ごとに1つ（更新したら置き換える） */
export type SavedBrief = { date: string; tone: Theme; items: Suggestion[]; costPercent: number; createdAt: string };

/** App Store（RevenueCat）と Web（Stripe）から読んだプランと契約（サーバーだけが書く） */
export type PlanRecord = {
  plan: Plan;
  expiresAt: string | null;
  checkedAt: string;
  /** 続いている契約。まだ読んだことがなければ null */
  subscriptions: SubscriptionInfo[] | null;
};

/** アプリの AI の設定（users/{uid}/addonSettings/ai_assistant の config。本人が書く） */
export type AiSettings = { instructions: string | null };

/** 使用量・履歴・プランの保存先。本番は Firestore、テストはメモリ */
export interface Store {
  /** 今日の AI の費用（米ドル）を足し、足した後の今日の合計を返す（今月・全員の合計にも足す） */
  addCost(userId: string, date: string, usd: number): Promise<number>;
  getCost(userId: string, date: string): Promise<number>;
  /** その月（YYYY-MM）の AI の費用の合計（米ドル） */
  getMonthCost(userId: string, month: string): Promise<number>;
  /** その日の、全員の AI の費用の合計（米ドル） */
  getTotalCost(date: string): Promise<number>;
  /** 今日の AI 呼び出し回数を1増やす（記録用） */
  incrementUsage(userId: string, date: string): Promise<number>;
  /** その日に「AIで更新」を使った回数を delta だけ足し、足した後の回数を返す */
  addBriefCount(userId: string, date: string, delta: number): Promise<number>;
  getBriefCount(userId: string, date: string): Promise<number>;
  /** AI の依頼の鍵を取る（1人が同時に送れる AI の依頼は1つまで）。ttlSeconds を過ぎた鍵は取り直せる */
  acquireAiLock(userId: string, token: string, ttlSeconds: number): Promise<boolean>;
  releaseAiLock(userId: string, token: string): Promise<void>;
  /** 操作の回数を1つ数え、今の区切り（windowSeconds 秒）の中での回数を返す */
  hitRateLimit(userId: string, key: string, windowSeconds: number): Promise<number>;

  /** チャット履歴に足す（users/{uid}/aiMessages） */
  addMessages(userId: string, messages: (ChatMessage & { changes?: StoredChange[] })[]): Promise<void>;
  /** 古い順に、直近 limit 件 */
  recentMessages(userId: string, limit: number): Promise<ChatMessage[]>;

  getPlan(userId: string): Promise<PlanRecord | null>;
  setPlan(userId: string, record: PlanRecord): Promise<void>;

  /** Web の申し込みの準備の鍵（1人が同時に2つの申し込みを始めないように） */
  acquireBillingLock(userId: string, token: string, ttlSeconds: number): Promise<boolean>;
  releaseBillingLock(userId: string, token: string): Promise<void>;
  /** この人の Stripe の顧客 ID（本番用とテスト用は別） */
  getStripeCustomer(userId: string, livemode: boolean): Promise<string | null>;
  setStripeCustomer(userId: string, customer: string, livemode: boolean): Promise<void>;
  /** Stripe がテスト用の鍵のあいだも、Web で購入できる人か（Firebase コンソールで印を付ける） */
  isWebPurchaseTester(userId: string): Promise<boolean>;

  saveBrief(userId: string, brief: SavedBrief): Promise<void>;
  getAiSettings(userId: string): Promise<AiSettings>;

  /** アカウントを消したときに、サーバーだけが書くデータ（使用量・プラン）を消す */
  deleteAccount(userId: string): Promise<void>;
}
