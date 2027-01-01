import type { Store } from "./store/types";

// 悪用・異常な費用を止めるための決まり（AI の予算とは別）。
// 1. 1人が短い時間に送れる回数
// 2. 全員の AI の費用の、1日の上限（プログラムの不具合や、たくさんのアカウントを使った悪用に備える最後の安全装置）

/** 回数の決まり（windowSeconds 秒あたり max 回まで） */
export const RATE_LIMITS = {
  /** チャットの送信（AI を使わずアプリで処理するものも含む） */
  chat: { max: 20, windowSeconds: 60 },
  /** AI を使う依頼（チャット・おすすめ・ひと言） */
  ai: { max: 20, windowSeconds: 60 },
  /** プランの確認（RevenueCat に問い合わせる） */
  billing: { max: 20, windowSeconds: 60 },
  /** Web 版の通知の登録・テスト */
  push: { max: 30, windowSeconds: 60 },
} as const;
export type RateKind = keyof typeof RATE_LIMITS;

export class RateLimitError extends Error {
  constructor() {
    super("操作が多すぎます。少し待ってから、もう一度お試しください");
  }
}

/** 回数を数え、多すぎれば RateLimitError。数えられないときは記録だけして通す */
export async function rateLimit(store: Store, userId: string, kind: RateKind): Promise<void> {
  const { max, windowSeconds } = RATE_LIMITS[kind];
  let count: number;
  try {
    count = await store.hitRateLimit(userId, kind, windowSeconds);
  } catch (err) {
    console.error("回数の制限を確かめられませんでした", err);
    return;
  }
  if (count > max) throw new RateLimitError();
}

/** 全員の AI の費用が、1日の上限に達して止めている */
export class AiPausedError extends Error {
  constructor() {
    super("AIの利用が一時的に止まっています。時間をおいて、もう一度お試しください");
  }
}

/** 全員の AI の費用の、1日の上限（米ドル）。環境変数 AI_DAILY_LIMIT_USD で変えられ、"off" で上限なし */
export function globalLimit(env: Record<string, string | undefined> = process.env): number {
  const v = env.AI_DAILY_LIMIT_USD;
  if (v?.trim().toLowerCase() === "off") return Infinity;
  const n = Number(v);
  return v !== undefined && v.trim() !== "" && Number.isFinite(n) && n > 0 ? n : 50;
}

/** 全員の AI の費用が上限に達していれば AiPausedError。読めないときは記録だけして通す */
export async function checkGlobalLimit(store: Store, date: string): Promise<void> {
  const limit = globalLimit();
  if (limit === Infinity) return;
  let total: number;
  try {
    total = await store.getTotalCost(date);
  } catch (err) {
    console.error("全員の AI の費用を読めませんでした", err);
    return;
  }
  if (total >= limit) {
    console.error(`全員の AI の費用が1日の上限に達したため、AI を止めています（${date}：$${total.toFixed(2)}）`);
    throw new AiPausedError();
  }
}
