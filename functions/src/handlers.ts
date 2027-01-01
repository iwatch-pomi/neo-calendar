import { z } from "zod";
import { runAgent } from "./agent";
import { SuggestError, generateSuggestions } from "./brief";
import { AiBusyError, BudgetExceededError, currentUsage, withAiBudget } from "./budget";
import { RecordingCalendar, type CalendarSource, type ChangeItem, type ChangeSetJson } from "./calendar";
import { MODELS, modelFor, modelLabel } from "./claude";
import { parseCommand, runCommand, type LocalCommand } from "./commands";
import { HISTORY_LIMIT, compactHistory } from "./context-window";
import { AiPausedError, RateLimitError, rateLimit } from "./guards";
import { PlanUnknownError } from "./billing";
import { interruptInstruction, interruptLabel, parseInterrupt } from "./interrupt";
import type { Usage } from "./limits";
import { BRIEF_LEVELS, PLANS, allowedMode, hasAi, type Plan } from "./plans";
import { OverBudgetError, TimeUpError } from "./pricing";
import { QuoteError, generateQuote } from "./quote";
import type { Store, Suggestion } from "./store/types";
import { isLive, type SubscriptionInfo } from "./subscriptions";
import { DEFAULT_TZ, dayRange, localDateString, safeTimeZone } from "./time";
import { WebBillingError } from "./web-billing";

// Cloud Functions の各呼び出しの中身（Firebase に依存しないので、テストでそのまま呼べる）。
// index.ts が、ログインしたユーザーの uid と、Firestore の store・source を渡す。
// 使用量の日付は、運営の日付（日本時間）で数える（端末から送られる tz を変えても増えない）

export type Deps = {
  store: Store;
  userId: string;
  /** 予定と ToDo の読み出し元 */
  source: CalendarSource;
  /** 今のプラン（App Store と Web の契約から決める） */
  plan: () => Promise<Plan>;
  /** Web（Stripe）で申し込めるか（Web で売っていないあいだは渡さない） */
  webPurchase?: () => Promise<boolean>;
  now?: Date;
};

/** 呼び出し側に返すエラー（index.ts で HttpsError にする） */
export class HandlerError extends Error {
  constructor(
    public code: "invalid-argument" | "failed-precondition" | "resource-exhausted",
    message: string,
    public details?: Record<string, unknown>,
  ) {
    super(message);
  }
}

/** AI を使えるプランに入っていない（AI はライト以上。ミニは Googleカレンダー連携だけ） */
export class PlanRequiredError extends HandlerError {
  constructor(plan: Plan = "none") {
    super(
      "failed-precondition",
      plan === "none" ? "AIアシスタントは有料プランで使えます" : "AIアシスタントはライト以上のプランで使えます",
      { reason: "plan_required" },
    );
  }
}

const USAGE_TZ = DEFAULT_TZ;

/** AI を使えるプラン（ライト以上）。使えなければ PlanRequiredError */
async function paidPlan(deps: Deps): Promise<Exclude<Plan, "none">> {
  const plan = await deps.plan();
  if (plan === "none" || !hasAi(plan)) throw new PlanRequiredError(plan);
  return plan;
}

function parse<T extends z.ZodType>(schema: T, data: unknown): z.infer<T> {
  const r = schema.safeParse(data);
  if (!r.success) throw new HandlerError("invalid-argument", "入力が正しくありません");
  return r.data;
}

// ---------- チャット ----------

const interruptSettings = z.object({ start: z.enum(["now", "after_current"]), mode: z.enum(["slide", "trim"]) });

export const chatInput = z.object({
  message: z.string().trim().min(1).max(1000),
  tz: z.string().optional(),
  /** 割り込みモード（オンのときだけ送られる） */
  interrupt: interruptSettings.optional(),
  /** 「割り込み30分」などで使う、開始・後ろの予定の選び方（割り込みモードがオフでも送られる） */
  interruptPrefs: interruptSettings.optional(),
  aiMode: z.enum(["save", "normal", "boost", "max"]).default("save"),
  tone: z.enum(["soft", "stoic"]).default("soft"),
  /** 「AIでやり直す」：節約モードでも、アプリでは処理せず必ず AI に任せる */
  forceAi: z.boolean().default(false),
});

export type ChatResult = {
  reply: string;
  /** アプリが反映する変更（空なら変更なし） */
  changes: ChangeSetJson;
  /** 結果カードに出す予定 */
  items: ChangeItem[];
  usage: Usage;
  costPercent: number;
  /** AI を使わずにアプリで処理した */
  local: boolean;
  /** 使ったモデルの名前（Haiku・Sonnet・Opus）。アプリで処理したときは null */
  model: string | null;
  /** 実際に使ったモード（プランに無いモードは下げる） */
  aiMode: string;
};

export async function handleChat(deps: Deps, data: unknown): Promise<ChatResult> {
  const input = parse(chatInput, data);
  const { store, userId } = deps;
  const now = deps.now ?? new Date();
  const tz = safeTimeZone(input.tz);
  const plan = await paidPlan(deps);
  // AI を使わずに処理する依頼も、履歴に書き込むので、短い時間に送れる回数を決める
  await rateLimit(store, userId, "chat");

  const recording = new RecordingCalendar(deps.source);
  const { message, interrupt, tone } = input;
  // プランに無いモード（ライトで最大など）は、使えるいちばん上のモードに下げる（画面だけに頼らない）
  const aiMode = allowedMode(plan, input.aiMode);
  // 履歴には、割り込みモードで送ったことが分かる形で残す（AI にも伝わる）
  const userText = interrupt ? interruptLabel(message) : message;

  // 節約モード：アプリで読める依頼は AI を使わずに処理する（使用量は減らない）
  let command: LocalCommand | null = null;
  if (aiMode === "save" && !input.forceAi) {
    const i = interrupt ? parseInterrupt(message) : null;
    command = interrupt ? i && { kind: "interrupt", ...i } : parseCommand(message);
  }
  if (command) {
    const prefs = interrupt ?? input.interruptPrefs ?? { start: "now", mode: "slide" };
    const reply = await runCommand(command, recording, { tz, now, interrupt: prefs, tone });
    // アプリでは決められなかった（空き時間が見つからないなど）ときは、下の AI に任せる
    if (reply !== null) {
      const items = recording.items();
      await store.addMessages(userId, [
        { role: "user", content: userText },
        { role: "assistant", content: reply, changes: items },
      ]);
      const usage = await currentUsage({ store, userId, tz: USAGE_TZ, now, plan });
      return { reply, changes: recording.changes(), items, usage, costPercent: 0, local: true, model: null, aiMode };
    }
  }

  // 直近5件はそのまま、その前の5件は短い要約にして渡す（費用を下げる）
  const history = compactHistory(await store.recentMessages(userId, HISTORY_LIMIT));
  const instructions = PLANS[plan].customInstructions ? (await store.getAiSettings(userId).catch(() => ({ instructions: null }))).instructions : null;
  const prompt = interrupt ? `${interruptInstruction(interrupt)}\n${message}` : message;
  const model = modelFor(aiMode, message);
  const { result, usage, costPercent } = await withAiBudget({ store, userId, tz: USAGE_TZ, now, plan }, async (meter) => {
    try {
      const { reply } = await runAgent({ message: prompt, history, calendar: recording, tz, now, meter, model, tone, instructions });
      return { reply, fatal: null };
    } catch (err) {
      // 予算の残りや時間が足りない（AI を呼ぶ前に断った）は、そのまま画面に伝える
      if (err instanceof OverBudgetError || err instanceof TimeUpError) return { reply: "", fatal: err };
      console.error(err);
      let reply = "AIの処理中にエラーが発生しました。";
      if (recording.ops.length) reply += "途中までの変更は［元に戻す］で取り消せます。";
      return { reply, fatal: null };
    }
  });
  if (result.fatal) throw result.fatal;
  const items = recording.items();
  await store.addMessages(userId, [
    { role: "user", content: userText },
    { role: "assistant", content: result.reply, changes: items },
  ]);
  return { reply: result.reply, changes: recording.changes(), items, usage, costPercent, local: false, model: modelLabel(model), aiMode };
}

// ---------- AIで更新（AIブリーフ） ----------

function isRealDate(s: string): boolean {
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
}

export const briefInput = z.object({
  // 形だけでなく、ある日付か（2026-02-31 などは、日付の計算でエラーになる）
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(isRealDate),
  tz: z.string().optional(),
  tone: z.enum(["soft", "stoic"]).default("soft"),
});

export type BriefResult = { suggestions: Suggestion[]; usage: Usage; costPercent: number; at: string; briefsLeft: number | null };

/** 今日あと何回「AIで更新」を使えるか。null は回数の上限なし */
async function briefsLeft(store: Store, userId: string, plan: Plan, today: string): Promise<number | null> {
  const limit = PLANS[plan].briefsPerDay;
  if (limit === null) return null;
  const used = await store.getBriefCount(userId, today).catch(() => 0);
  return Math.max(0, limit - used);
}

export async function handleBrief(deps: Deps, data: unknown): Promise<BriefResult> {
  const input = parse(briefInput, data);
  const { store, userId } = deps;
  const now = deps.now ?? new Date();
  const tz = safeTimeZone(input.tz);
  const plan = await paidPlan(deps);
  const countDay = localDateString(now, USAGE_TZ);

  // 回数の上限があるプラン（ライト）は、AI を呼ぶ前に1回分を数える（同時に押されても2回は通らない）
  const limit = PLANS[plan].briefsPerDay;
  let used = 0;
  if (limit !== null) {
    used = await store.addBriefCount(userId, countDay, 1);
    if (used > limit) {
      await store.addBriefCount(userId, countDay, -1).catch(() => 0);
      throw new HandlerError(
        "resource-exhausted",
        `${PLANS[plan].label}プランの「AIで更新」は1日${limit}回までです。明日の0時にまた使えます`,
        { reason: "brief_limit", briefsLeft: 0 },
      );
    }
  }
  // AI のおすすめを作れなかったときは、数えた1回分を戻す（もう一度押せるように）
  const refund = () => (limit !== null ? store.addBriefCount(userId, countDay, -1).catch(() => 0) : Promise.resolve(0));

  const calendar = new RecordingCalendar(deps.source);
  const { start, end } = dayRange(input.date, tz);
  const today = localDateString(now, tz);
  const instructions = PLANS[plan].customInstructions ? (await store.getAiSettings(userId).catch(() => ({ instructions: null }))).instructions : null;
  const run = async () => {
    const [events, inbox] = await Promise.all([calendar.list(start, end), calendar.inbox()]);
    return withAiBudget({ store, userId, tz: USAGE_TZ, now, plan }, (meter) =>
      generateSuggestions(meter, {
        date: input.date,
        tz,
        now,
        today,
        events,
        inbox,
        tone: input.tone,
        model: MODELS[BRIEF_LEVELS[PLANS[plan].brief].model],
        instructions,
      }).catch((err) => {
        if (err instanceof SuggestError) return err;
        throw err;
      }),
    );
  };
  const { result, usage, costPercent } = await run().catch(async (err) => {
    await refund();
    throw err;
  });
  if (result instanceof SuggestError) {
    await refund();
    throw new HandlerError("resource-exhausted", result.message, { reason: "brief_failed" });
  }
  const at = now.toISOString();
  // ほかの端末でも見られるように保存する（同じ日付・口調のものは新しいものに置き換える）
  await store
    .saveBrief(userId, { date: input.date, tone: input.tone, items: result, costPercent, createdAt: at })
    .catch((err) => console.error("AI のおすすめを保存できませんでした", err));
  return { suggestions: result, usage, costPercent, at, briefsLeft: limit === null ? null : Math.max(0, limit - used) };
}

// ---------- ストイックのひと言 ----------

export const quoteInput = z.object({
  slot: z.enum(["morning", "day", "evening", "night"]),
  recent: z.array(z.string().max(60)).max(5).optional(),
});

export async function handleQuote(deps: Deps, data: unknown): Promise<{ quote: string; usage: Usage; costPercent: number }> {
  const input = parse(quoteInput, data);
  const { store, userId } = deps;
  const plan = await paidPlan(deps);
  const { result, usage, costPercent } = await withAiBudget({ store, userId, tz: USAGE_TZ, now: deps.now, plan }, (meter) =>
    generateQuote(meter, { slot: input.slot, recent: input.recent }).catch((err) => {
      if (err instanceof QuoteError) return err;
      throw err;
    }),
  );
  if (result instanceof QuoteError) throw new HandlerError("resource-exhausted", result.message, { reason: "quote_failed" });
  return { quote: result, usage, costPercent };
}

// ---------- プランと残り ----------

export type StatusResult = {
  plan: Plan;
  usage: Usage;
  briefsLeft: number | null;
  modes: string[];
  googleCalendar: boolean;
  /** 続いている契約（どこで契約しているか）。アプリはこれを見て、もう片方の購入ボタンを止める */
  subscriptions: SubscriptionInfo[];
  /** Web（Stripe）で申し込めるか */
  webPurchase: boolean;
};

export async function handleStatus(deps: Deps): Promise<StatusResult> {
  const { store, userId } = deps;
  const now = deps.now ?? new Date();
  const plan = await deps.plan();
  const usage = await currentUsage({ store, userId, tz: USAGE_TZ, now, plan });
  const left = hasAi(plan) ? await briefsLeft(store, userId, plan, localDateString(now, USAGE_TZ)) : 0;
  const [record, webPurchase] = await Promise.all([store.getPlan(userId), deps.webPurchase?.() ?? false]);
  const subscriptions = (record?.subscriptions ?? []).filter((s) => isLive(s, now));
  return { plan, usage, briefsLeft: left, modes: PLANS[plan].modes, googleCalendar: PLANS[plan].googleCalendar, subscriptions, webPurchase };
}

/** 画面に出すエラーの理由（index.ts で HttpsError に変える） */
export function describeError(err: unknown): { code: string; message: string; details?: Record<string, unknown> } | null {
  if (err instanceof HandlerError) return { code: err.code, message: err.message, details: err.details };
  if (err instanceof WebBillingError) return { code: err.code, message: err.message, details: { reason: err.reason } };
  if (err instanceof PlanUnknownError) return { code: "unavailable", message: err.message, details: { reason: "plan_unknown" } };
  if (err instanceof BudgetExceededError) return { code: "resource-exhausted", message: err.message, details: { reason: "budget", usage: err.usage } };
  if (err instanceof RateLimitError) return { code: "resource-exhausted", message: err.message, details: { reason: "rate" } };
  if (err instanceof AiBusyError) return { code: "aborted", message: err.message, details: { reason: "busy" } };
  if (err instanceof AiPausedError) return { code: "unavailable", message: err.message, details: { reason: "paused" } };
  if (err instanceof OverBudgetError) return { code: "resource-exhausted", message: err.message, details: { reason: "budget" } };
  if (err instanceof TimeUpError) return { code: "deadline-exceeded", message: err.message, details: { reason: "time" } };
  return null;
}
