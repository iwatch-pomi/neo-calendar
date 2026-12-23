// Claude API の料金（米ドル / 100万トークン）。2026-12 時点の公式料金。料金が変わったらここを直す
// cacheWrite は 5分キャッシュの書き込み（入力の1.25倍）、cacheRead はキャッシュの読み込み
// longPrompt：1回に送る入力（キャッシュを含む）が overTokens を超えると、すべての単価が factor 倍になる
// （Haiku 5.5 は 10万トークンまで $0.10 / $0.50、それを超えると $0.50 / $2.50）
type Price = {
  input: number;
  output: number;
  cacheRead: number;
  longPrompt?: { overTokens: number; factor: number };
};

const PRICES: Record<string, Price> = {
  "claude-fable-5-1": { input: 10, output: 50, cacheRead: 0.25 },
  "claude-opus-5-6": { input: 4, output: 20, cacheRead: 0.2 },
  "claude-opus-5-5": { input: 4, output: 20, cacheRead: 0.2 },
  "claude-opus-5": { input: 5, output: 25, cacheRead: 0.5 },
  "claude-opus-4-8": { input: 5, output: 25, cacheRead: 0.5 },
  "claude-sonnet-5-6": { input: 2, output: 10, cacheRead: 0.1 },
  "claude-sonnet-5-5": { input: 2, output: 10, cacheRead: 0.1 },
  "claude-sonnet-5": { input: 2, output: 10, cacheRead: 0.2 },
  "claude-haiku-5-5": {
    input: 0.1,
    output: 0.5,
    cacheRead: 0.01,
    longPrompt: { overTokens: 100_000, factor: 5 },
  },
};
// 表にないモデル（新しいモデルや、断られたときの代わりのモデル）は、高めに見積もる
const UNKNOWN: Price = { input: 10, output: 50, cacheRead: 1 };

export type TokenUsage = {
  input_tokens?: number | null;
  output_tokens?: number | null;
  cache_creation_input_tokens?: number | null;
  cache_read_input_tokens?: number | null;
};

/** そのモデルの単価。[promptTokens]（1回に送る入力の合計）が長いときの割増も入れる */
function priceOf(model: string, promptTokens = 0): Price {
  const p = PRICES[model] ?? PRICES[model.replace(/-\d{8}$/, "")] ?? UNKNOWN;
  const long = p.longPrompt;
  if (!long || promptTokens <= long.overTokens) return p;
  return { input: p.input * long.factor, output: p.output * long.factor, cacheRead: p.cacheRead * long.factor };
}

/** 1回の API 呼び出しの費用（米ドル） */
export function costUsd(model: string, usage: TokenUsage | null | undefined): number {
  if (!usage) return 0;
  const n = (v: number | null | undefined) => v ?? 0;
  const prompt = n(usage.input_tokens) + n(usage.cache_creation_input_tokens) + n(usage.cache_read_input_tokens);
  const p = priceOf(model, prompt);
  return (
    (n(usage.input_tokens) * p.input +
      n(usage.cache_creation_input_tokens) * p.input * 1.25 +
      n(usage.cache_read_input_tokens) * p.cacheRead +
      n(usage.output_tokens) * p.output) /
    1_000_000
  );
}

/** usage.iterations の1件（やり直しの1回分）。断ったモデルは message、代わりに答えたモデルは fallback_message */
type IterationUsage = TokenUsage & { type?: string; model?: string | null };

/**
 * 1回の呼び出しの費用（米ドル）。
 * AI が断り、Anthropic が別のモデルでやり直したとき（server-side fallback）は、上の usage の数字は「答えたモデルの分」だけで、
 * 断ったモデルの分は usage.iterations にしか出ない。そのときは、やり直しの1回ずつを、それぞれのモデルの料金で足す。
 * 断ったときの費用がかかるかどうかは断った理由で変わるが、分からないので、いつも数える（多めに数える）
 */
export function responseCostUsd(
  requestedModel: string,
  response: { model?: string | null; usage?: (TokenUsage & { iterations?: IterationUsage[] | null }) | null },
): number {
  const top = costUsd(response.model ?? requestedModel, response.usage);
  const iterations = response.usage?.iterations;
  if (!iterations?.length) return top;
  const each = iterations.reduce((sum, it) => sum + costUsd(it.model ?? requestedModel, it), 0);
  return Math.max(top, each);
}

/** 1回の依頼（AI とのやり取り数回分）の費用を足し合わせる */
export class CostMeter {
  usd = 0;

  /**
   * limitUsd：この依頼で使ってよい額（米ドル）。今日と今月の予算の残りの少ないほう（withAiBudget が決める）
   * persist：AI を1回呼ぶたびに、その費用をすぐ記録する先（処理が途中で打ち切られても、使った分が残るように）
   * deadline：AI の返事を待ってよい時刻（ミリ秒）。サーバーの実行時間の上限より前にする
   */
  /** 直前の呼び出しの入力：文字数からの見積もりと、実際のトークン数（次の見積もりを実際に近づける） */
  lastInput: { model: string; estimated: number; actual: number } | null = null;

  constructor(
    public limitUsd = Infinity,
    private persist?: (usd: number) => Promise<void>,
    public deadline = Infinity,
  ) {}

  add(model: string, usage: TokenUsage | null | undefined) {
    this.usd += costUsd(model, usage);
  }

  /** AI を1回呼んだ費用を足し、すぐに記録する */
  async charge(usd: number): Promise<void> {
    this.usd += usd;
    await this.persist?.(usd);
  }

  /** この依頼で、あと使える額 */
  get leftUsd(): number {
    return this.limitUsd - this.usd;
  }

  /** AI の返事を、あと何ミリ秒待てるか */
  get leftMs(): number {
    return this.deadline - Date.now();
  }
}

/** AI を1回呼ぶのに最低限ほしい時間（ミリ秒）。これより短ければ呼ばない */
export const MIN_CALL_MS = 8000;

/** 時間が足りず、AI を呼ばなかった（サーバーの実行時間の上限に近い） */
export class TimeUpError extends Error {
  constructor() {
    super("AIの処理に時間がかかりすぎたため、止めました。依頼を短くして、もう一度お試しください");
  }
}

/** 1回の呼び出しの最悪の費用（入力はキャッシュの書き込み 1.25倍、返事は max_tokens まで書いた場合） */
export function worstCaseUsd(model: string, inputTokens: number, maxTokens: number): number {
  const p = priceOf(model, inputTokens);
  return (inputTokens * p.input * 1.25 + maxTokens * p.output) / 1_000_000;
}

/** 予算の残りが足りず、AI を呼ばなかった（この依頼で使える額では、短い返事も作れない） */
export class OverBudgetError extends Error {
  constructor() {
    super("今日のAIの残りでは、この依頼を最後まで処理できません。モードを下げるか、明日もう一度お試しください");
  }
}

/** 送る前の入力のトークン数を、文字数から多めに見積もる。英数字はおよそ0.7、日本語などは1.5トークン／字。ツールの説明などの見えない分も足す */
const INPUT_OVERHEAD_TOKENS = 1500;
export function estimateInputTokens(payload: unknown): number {
  const text = JSON.stringify(payload) ?? "";
  let ascii = 0;
  for (let i = 0; i < text.length; i++) if (text.charCodeAt(i) < 128) ascii++;
  return Math.ceil(ascii * 0.7 + (text.length - ascii) * 1.5) + INPUT_OVERHEAD_TOKENS;
}

/**
 * 同じ依頼の2回目からは、前回の実際のトークン数に、増えた分の見積もりだけを足す。
 * 文字数からの見積もりは多めなので、全体を見積もり直すと、残りがあるのに止めてしまう
 */
export function refineInputTokens(meter: CostMeter, model: string, estimated: number): number {
  const last = meter.lastInput;
  if (!last || last.model !== model || last.actual <= 0 || estimated < last.estimated) return estimated;
  return Math.min(estimated, last.actual + (estimated - last.estimated));
}

/** 1回に出させる返事の長さ（トークン）の下限。これより短くしないと予算に入らないときは、AI を呼ばない */
export const MIN_OUTPUT_TOKENS = 1024;

/** 断られたときのやり直しの分まで残しておくのは、それでも返事をこの長さまで書けるとき（予定を20件まとめて作れるくらい） */
export const FALLBACK_MIN_OUTPUT_TOKENS = 2048;

/**
 * 予算の残り（budgetUsd）に入るように、返事の長さの上限（max_tokens）を決める。
 * 入力はキャッシュの書き込み（1.25倍）として多めに見積もる。入らないときは OverBudgetError
 */
export function fitMaxTokens(model: string, inputTokens: number, requested: number, budgetUsd: number): number {
  const p = priceOf(model, inputTokens);
  const left = budgetUsd - (inputTokens * p.input * 1.25) / 1_000_000;
  const fit = Math.floor((left * 1_000_000) / p.output);
  if (fit < Math.min(requested, MIN_OUTPUT_TOKENS)) throw new OverBudgetError();
  return Math.min(requested, fit);
}
