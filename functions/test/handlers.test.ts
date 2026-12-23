import { BudgetExceededError } from "../src/budget";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { setClaudeClientForTests } from "../src/claude";
import { HandlerError, PlanRequiredError, briefInput, handleBrief, handleChat, handleQuote, handleStatus, type Deps } from "../src/handlers";
import type { Plan } from "../src/plans";
import { MemoryStore } from "../src/store/memory";
import { at, block, date, source, todo, tz } from "./helpers";

// Claude API の偽物：決まった返事を順に返す（1回 = 入力 2000 + 出力 200 トークン）
const create = vi.fn();
const usage = { input_tokens: 2000, output_tokens: 200 };
const text = (t: string, model = "claude-haiku-5-5") => ({ model, stop_reason: "end_turn", usage, content: [{ type: "text", text: t }] });
const toolUse = (name: string, input: unknown) => ({
  model: "claude-haiku-5-5",
  stop_reason: "tool_use",
  usage,
  content: [{ type: "tool_use", id: `tu_${name}`, name, input }],
});

let store: MemoryStore;
const now = at("09:00");
const deps = (plan: Plan, blocks = [block("会議", "10:00", "11:00", { kind: "fixed" })], todos = [todo("t1", { title: "請求書" })]): Deps => ({
  store,
  userId: "u1",
  source: source(blocks, todos),
  plan: async () => plan,
  now,
});

beforeEach(() => {
  create.mockReset();
  store = new MemoryStore();
  setClaudeClientForTests({ beta: { messages: { create } } } as never);
});
afterEach(() => setClaudeClientForTests(null));

describe("aiChat", () => {
  it("有料プランでなければ断る（AI は呼ばない）", async () => {
    await expect(handleChat(deps("none"), { message: "15分延長", tz })).rejects.toBeInstanceOf(PlanRequiredError);
    expect(create).not.toHaveBeenCalled();
  });

  it("ミニ（Googleカレンダー連携だけ）では AI を使えない", async () => {
    await expect(handleChat(deps("mini"), { message: "15分延長", tz })).rejects.toMatchObject({
      message: "AIアシスタントはライト以上のプランで使えます",
      details: { reason: "plan_required" },
    });
    await expect(handleBrief(deps("mini"), { date: "2026-12-01", tz })).rejects.toBeInstanceOf(PlanRequiredError);
    await expect(handleQuote(deps("mini"), { slot: "morning" })).rejects.toBeInstanceOf(PlanRequiredError);
    expect(create).not.toHaveBeenCalled();
  });

  it("節約モードで読める依頼は、AI を使わずに処理する", async () => {
    const r = await handleChat(deps("plus", [block("作業", "08:30", "09:30")]), { message: "30分延長", tz, aiMode: "save" });
    expect(r.local).toBe(true);
    expect(create).not.toHaveBeenCalled();
    expect(r.changes.upsertBlocks).toMatchObject([{ id: "作業", end: at("10:00").toISOString() }]);
    expect(store.messages.get("u1")!.map((m) => m.role)).toEqual(["user", "assistant"]);
    expect(r.usage.remainingPercent).toBe(100);
  });

  it("「AIでやり直す」なら、節約モードで読める依頼も AI に任せる", async () => {
    create.mockResolvedValueOnce(text("延長しました。"));
    const r = await handleChat(deps("plus", [block("作業", "08:30", "09:30")]), { message: "30分延長", tz, aiMode: "save", forceAi: true });
    expect(r.local).toBe(false);
    expect(create).toHaveBeenCalledTimes(1);
  });

  it("AI が ToDo を予定に入れ、変更をアプリに返す（費用を記録する）", async () => {
    create
      .mockResolvedValueOnce(toolUse("get_schedule", { from: date, to: date }))
      .mockResolvedValueOnce(
        toolUse("create_blocks", { blocks: [{ title: "請求書", start: `${date}T13:00+09:00`, minutes: 30, energy: "LOW", todo_id: "t1" }] }),
      )
      .mockResolvedValueOnce(text("13:00-13:30 請求書を入れました。"));
    const r = await handleChat(deps("plus"), { message: "受信箱の請求書を午後に入れて", tz, aiMode: "normal" });
    expect(r.local).toBe(false);
    expect(r.reply).toContain("請求書");
    expect(r.items).toMatchObject([{ kind: "create", title: "請求書" }]);
    expect(r.changes.upsertTodos).toMatchObject([{ id: "t1", scheduledBlockId: r.items[0].id }]);
    expect(r.changes.upsertBlocks).toMatchObject([{ addonId: "ai_assistant", todoId: "t1", kind: "flex" }]);
    expect(create).toHaveBeenCalledTimes(3);
    expect(await store.getCost("u1", date)).toBeGreaterThan(0);
    // 履歴に結果カードも残す
    expect(store.messages.get("u1")!.at(-1)!.changes).toHaveLength(1);
  });

  it("残りが7割あれば、難しい依頼（Sonnet）を途中で止めない", async () => {
    // 実際にあった例：毎日1時間の予定。2回呼んで28%使ったところで、残り72%なのに止まっていた
    const real = (tokens: number, out: number) => ({ input_tokens: 0, cache_creation_input_tokens: tokens, output_tokens: out });
    const sonnet = { model: "claude-sonnet-5-5" };
    const blocks = Array.from({ length: 14 }, (_, i) => ({ title: "TOEIC", start: `2026-12-${10 + i}T19:00+09:00`, minutes: 60, energy: "HIGH" }));
    create
      .mockResolvedValueOnce({ ...toolUse("get_schedule", { from: date, to: "2026-12-23" }), ...sonnet, usage: real(4000, 300) })
      .mockResolvedValueOnce({ ...toolUse("create_blocks", { blocks }), ...sonnet, usage: real(5000, 250) })
      .mockResolvedValueOnce({ ...text("入れました。"), ...sonnet, usage: real(6000, 100) });
    const r = await handleChat(deps("plus", []), { message: "毎日1時間の勉強を入れて", tz, aiMode: "save" });
    expect(r.reply).toBe("入れました。");
    expect(create).toHaveBeenCalledTimes(3);
    // 1回ごとの最悪の費用は、いつも残りに入っている
    for (const [req] of create.mock.calls) expect(req.max_tokens).toBeGreaterThanOrEqual(1024);
  });

  it("本当に残りが足りないときは止め、続け方を伝える", async () => {
    await store.addCost("u1", date, 0.06);
    create.mockResolvedValueOnce({
      ...toolUse("create_repeating", { title: "x", from: date, to: "2026-12-12", time: "19:00", minutes: 60, energy: "LOW" }),
      model: "claude-sonnet-5-5",
      usage: { input_tokens: 12000, output_tokens: 800 },
    });
    const r = await handleChat(deps("plus", []), { message: "毎日1時間の勉強を入れて", tz, aiMode: "save" });
    expect(create).toHaveBeenCalledTimes(1);
    expect(r.items).toHaveLength(3);
    expect(r.reply).toContain("ここまでの変更はカレンダーに反映されています");
    expect(r.usage.exhausted).toBe(false);
  });

  it("プランに無いモードは下げる（ライトの最大 → 強化）", async () => {
    create.mockResolvedValueOnce(text("了解です。", "claude-sonnet-5-5"));
    const r = await handleChat(deps("plus"), { message: "今日の予定は？", tz, aiMode: "max" });
    expect(r.aiMode).toBe("boost");
    expect(create.mock.calls[0][0].model).toBe("claude-sonnet-5-5");
  });

  it("カスタム指示を AI に渡す", async () => {
    store.settings.set("u1", { instructions: "朝は集中する作業を入れて" });
    create.mockResolvedValueOnce(text("はい。"));
    await handleChat(deps("plus"), { message: "今日の予定は？", tz, aiMode: "normal" });
    const system = create.mock.calls[0][0].system as { text: string }[];
    expect(system.at(-1)!.text).toContain("朝は集中する作業を入れて");
  });

  it("入力がおかしいときは invalid-argument", async () => {
    await expect(handleChat(deps("plus"), { message: "" })).rejects.toMatchObject({ code: "invalid-argument" });
  });
});

describe("aiBrief", () => {
  const brief = JSON.stringify({ suggestions: [{ icon: "calendar", text: "13:00から空いています。", prompt: "13:00から請求書を入れて" }] });

  it("おすすめを作って保存する。ライトは回数の制限なし（AI の予算の範囲で何回でも）", async () => {
    create.mockResolvedValue(text(brief));
    const r = await handleBrief(deps("plus"), { date, tz });
    expect(r.suggestions).toHaveLength(1);
    expect(r.briefsLeft).toBeNull();
    expect(store.savedBriefs.size).toBe(1);
    // 受信箱の ToDo も渡す
    expect(create.mock.calls[0][0].messages[0].content).toContain("請求書");
    for (let i = 0; i < 4; i++) expect((await handleBrief(deps("plus"), { date, tz })).briefsLeft).toBeNull();
    expect(create).toHaveBeenCalledTimes(5);
  });


  it("回数の制限はないが、今日の AI を使い切ったら止まる（AI は呼ばない）", async () => {
    create.mockResolvedValue(text(brief));
    await store.addCost("u1", date, 0.1);
    await expect(handleBrief(deps("plus"), { date, tz })).rejects.toBeInstanceOf(BudgetExceededError);
    expect(create).not.toHaveBeenCalled();
  });

  it("読み取れない返事なら、数えた1回を戻す", async () => {
    create.mockResolvedValue(text("not json"));
    await expect(handleBrief(deps("plus"), { date, tz })).rejects.toBeInstanceOf(HandlerError);
    expect(await store.getBriefCount("u1", date)).toBe(0);
  });
});

describe("aiQuote・aiStatus", () => {
  it("ひと言を作る", async () => {
    create.mockResolvedValue(text("「積み上げた15分が、明日の自分を作る」"));
    const r = await handleQuote(deps("plus"), { slot: "morning" });
    expect(r.quote).toBe("積み上げた15分が、明日の自分を作る。");
  });

  it("プランと残りを返す", async () => {
    expect(await handleStatus(deps("none"))).toMatchObject({ plan: "none", modes: [], briefsLeft: 0, googleCalendar: false });
    expect(await handleStatus(deps("mini"))).toMatchObject({ plan: "mini", modes: [], briefsLeft: 0, googleCalendar: true });
    expect(await handleStatus(deps("plus"))).toMatchObject({ plan: "plus", briefsLeft: null, usage: { remainingPercent: 100 } });
  });
});

describe("入力の確認", () => {
  it("ない日付は受け付けない", () => {
    expect(briefInput.safeParse({ date: "2026-12-01", tz }).success).toBe(true);
    for (const d of ["2026-02-31", "9999-99-99", "2026-13-01"]) expect(briefInput.safeParse({ date: d, tz }).success, d).toBe(false);
  });
});
