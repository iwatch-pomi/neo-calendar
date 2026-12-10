import { AI_MODES, type AiMode } from "./interrupt";

// 有料プラン。AI と Googleカレンダー連携は有料プランだけが使える（無料の枠はない）。
// ミニ＝Googleカレンダー連携だけ（AI なし）。ライト以上＝Googleカレンダー連携＋AIアシスタント。
// 申し込みは App Store のアプリ内課金（サブスクリプション）で、RevenueCat が管理する。
// RevenueCat の「エンタイトルメント」の ID は、プランの ID（mini / plus / standard / pro）と同じにする。
// 金額・上限・使えるモードは、ここだけを書き換えれば変わる（アプリの表示の値段は App Store の値段を使う）

export type Plan = "none" | "mini" | "plus" | "standard" | "pro";
export type PaidPlan = Exclude<Plan, "none">;
/** 安い順。複数の契約があるときは、後ろ（上のプラン）を採る */
export const PAID_PLANS: PaidPlan[] = ["mini", "plus", "standard", "pro"];
/** AI を使えるプラン（ミニは Googleカレンダー連携だけで、AI は使えない） */
export const AI_PLANS: PaidPlan[] = ["plus", "standard", "pro"];

export type BriefLevel = "simple" | "detailed";

export type PlanRule = {
  label: string;
  /** 画面に出す短い説明 */
  tagline: string;
  /** 月の料金の目安（円）。実際の値段は App Store で決める */
  priceYen: number;
  /** 1か月の AI の予算（米ドル）。毎月1日の0時に戻る */
  monthlyUsd: number;
  /** 1日の AI の予算（米ドル）。使わない日の分を使う日に回せるよう、月÷30 より多めにする */
  dailyUsd: number;
  /** AI を使える回数の目安（通常モード。依頼の内容で変わる） */
  guide: string;
  /** 使える AI の使い方（モード） */
  modes: AiMode[];
  /** 「AIで更新」（AIブリーフ）を1日に何回まで使えるか。0 は使えない、null は上限なし（AI の予算の範囲で） */
  briefsPerDay: number | null;
  /** AIブリーフの中身。simple＝簡易版（Haiku）／detailed＝詳しい版（Sonnet） */
  brief: BriefLevel;
  /** AI へのカスタム指示を使えるか（毎回 AI に送るので費用が増える） */
  customInstructions: boolean;
  /** Googleカレンダー連携を使えるか（アプリ側で確かめる。サーバーは Google の予定に触れない） */
  googleCalendar: boolean;
};

/** AIブリーフの段階ごとの、画面に出す名前と、使う AI（claude.ts の MODELS のキー） */
export const BRIEF_LEVELS: Record<BriefLevel, { name: string; ai: string; model: "light" | "standard" }> = {
  simple: { name: "簡易版", ai: "Haiku", model: "light" },
  detailed: { name: "詳しい版", ai: "Sonnet", model: "standard" },
};

// 値段の並べ方：スタンダードは、プロと200円しか違わないのに AI は半分以下で、最大モードも無い。
// どの有料プランも、為替（1ドル200円）・API の3割値上げ・App Store の手数料30%でも、
// AI を上限まで使われて赤字にならない値段にする（test/plans.test.ts）
export const PLANS: Record<Plan, PlanRule> = {
  none: {
    label: "未加入",
    tagline: "AIアシスタントとGoogleカレンダー連携は有料プランで使えます",
    priceYen: 0,
    monthlyUsd: 0,
    dailyUsd: 0,
    guide: "",
    modes: [],
    briefsPerDay: 0,
    brief: "simple",
    customInstructions: false,
    googleCalendar: false,
  },
  mini: {
    label: "ミニ",
    tagline: "Googleカレンダー連携だけ",
    priceYen: 150,
    monthlyUsd: 0,
    dailyUsd: 0,
    guide: "",
    modes: [],
    briefsPerDay: 0,
    brief: "simple",
    customInstructions: false,
    googleCalendar: true,
  },
  plus: {
    label: "ライト",
    tagline: "強化モード（Sonnet）まで使える",
    priceYen: 480,
    monthlyUsd: 1.2,
    dailyUsd: 0.1,
    guide: "1日5回・月60回ほど",
    modes: ["save", "normal", "boost"],
    briefsPerDay: 1,
    brief: "simple",
    customInstructions: true,
    googleCalendar: true,
  },
  standard: {
    label: "スタンダード",
    tagline: "AIをもう少し使える・詳しいAIブリーフ",
    priceYen: 1780,
    monthlyUsd: 2,
    dailyUsd: 0.2,
    guide: "1日10回・月100回ほど",
    modes: ["save", "normal", "boost"],
    briefsPerDay: null,
    brief: "detailed",
    customInstructions: true,
    googleCalendar: true,
  },
  pro: {
    label: "プロ",
    tagline: "AIたっぷり・最大モード（Opus）も使える",
    priceYen: 1980,
    monthlyUsd: 4.5,
    dailyUsd: 0.5,
    guide: "1日25回・月220回ほど",
    modes: ["save", "normal", "boost", "max"],
    briefsPerDay: null,
    brief: "detailed",
    customInstructions: true,
    googleCalendar: true,
  },
};

export function isPaidPlan(v: unknown): v is PaidPlan {
  return typeof v === "string" && (PAID_PLANS as string[]).includes(v);
}

/** 保存された値をプランにする。読めないもの・無いものは未加入 */
export function toPlan(v: unknown): Plan {
  return isPaidPlan(v) ? v : "none";
}

/** 複数のエンタイトルメントから、いちばん上のプラン */
export function highestPlan(ids: Iterable<string>): Plan {
  let best: Plan = "none";
  for (const id of ids) if (isPaidPlan(id) && PAID_PLANS.indexOf(id) > (best === "none" ? -1 : PAID_PLANS.indexOf(best))) best = id;
  return best;
}

/** AI を使えるプランか */
export function hasAi(plan: Plan): boolean {
  return PLANS[plan].modes.length > 0;
}

export function canUse(plan: Plan, mode: AiMode): boolean {
  return PLANS[plan].modes.includes(mode);
}

/** そのプランで使えないモードは、使えるいちばん上のモードに下げる（画面だけに頼らず、サーバーでも必ず通す） */
export function allowedMode(plan: Plan, mode: AiMode): AiMode {
  if (canUse(plan, mode)) return mode;
  const below = AI_MODES.slice(0, AI_MODES.indexOf(mode)).filter((m) => canUse(plan, m));
  return below.at(-1) ?? PLANS[plan].modes[0] ?? "save";
}

/** AIブリーフ1回のおおよその費用（米ドル）。画面で「今日のAIの◯%」と出すのに使う */
export const BRIEF_COST_USD: Record<BriefLevel, number> = { simple: 0.001, detailed: 0.02 };
