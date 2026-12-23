import { describe, expect, it } from "vitest";
import { MemorySource, RecordingCalendar } from "../src/calendar";
import { ToolError, executeTool } from "../src/tools";
import { at, block, date, source, todo, tz } from "./helpers";

const now = at("08:00");

describe("ツール", () => {
  it("get_schedule は予定・空き枠・受信箱の ToDo を返す", async () => {
    const cal = new RecordingCalendar(
      source([block("会議", "10:00", "11:00", { kind: "fixed" }), block("作業", "11:00", "12:00")], [todo("t1", { priority: 2 })]),
    );
    const r = (await executeTool("get_schedule", { from: date, to: date }, { calendar: cal, tz, now })) as {
      inbox: { id: string; priority: string }[];
      days: { events: { id: string; ai: boolean }[]; free: unknown[] }[];
    };
    expect(r.inbox).toEqual([expect.objectContaining({ id: "t1", priority: "HIGH" })]);
    expect(r.days[0].events.map((e) => [e.id, e.ai])).toEqual([
      ["会議", false],
      ["作業", true],
    ]);
    expect(r.days[0].free.length).toBeGreaterThan(0);
  });

  it("create_blocks は todo_id で ToDo を予定に入れる", async () => {
    const cal = new RecordingCalendar(source([], [todo("t1")]));
    await executeTool(
      "create_blocks",
      { blocks: [{ title: "t1", start: `${date}T13:00+09:00`, minutes: 30, energy: "LOW", todo_id: "t1" }] },
      { calendar: cal, tz, now },
    );
    expect(cal.changes().upsertTodos).toMatchObject([{ id: "t1", scheduledBlockId: expect.any(String) }]);
  });

  it("ずらせない予定は変えられない", async () => {
    const cal = new RecordingCalendar(source([block("会議", "10:00", "11:00", { kind: "fixed" })]));
    await expect(executeTool("delete_block", { id: "会議" }, { calendar: cal, tz, now })).rejects.toBeInstanceOf(ToolError);
    expect(cal.ops).toEqual([]);
  });

  it("shift_following は、ずらせる予定だけを動かす", async () => {
    const cal = new RecordingCalendar(
      source([block("a", "09:00", "10:00"), block("会議", "12:00", "13:00", { kind: "fixed" }), block("b", "14:00", "15:00")]),
    );
    await executeTool("shift_following", { from: `${date}T09:00+09:00`, minutes: 30 }, { calendar: cal, tz, now });
    const list = await cal.list(at("00:00"), at("23:59"));
    expect(list.find((b) => b.id === "会議")!.start).toBe(at("12:00").toISOString());
    expect(list.find((b) => b.id === "b")!.start).toBe(at("14:30").toISOString());
  });

  it("create_repeating は、毎日の予定を1回で作り、ふさがっている日は近い空きに移す", async () => {
    // 3日目は 18:30-20:30、4日目は終日ふさがっている
    const cal = new RecordingCalendar(
      new MemorySource([
        { id: "飲み会", title: "飲み会", start: at("18:30", "2026-12-12"), end: at("20:30", "2026-12-12"), kind: "fixed", status: "planned" },
        { id: "学会", title: "学会", start: at("06:00", "2026-12-13"), end: at("23:30", "2026-12-13"), kind: "fixed", status: "planned" },
      ]),
    );
    const args = { title: "TOEIC", from: "2026-12-10", to: "2027-02-01", time: "19:00", minutes: 60, energy: "HIGH" };
    const r = (await executeTool("create_repeating", args, { calendar: cal, tz, now: at("09:00") })) as Record<string, unknown>;
    expect(r).toMatchObject({ created: 53, moved: ["2026-12-12T17:30+09:00"], skipped: ["2026-12-13"] });
    expect(cal.changes().upsertBlocks).toHaveLength(53);
    // AI に返す量は、件数が増えてもほとんど変わらない
    expect(JSON.stringify(r).length).toBeLessThan(400);
  });

  it("create_repeating は、曜日・飛ばす・過ぎた時刻・多すぎる件数を扱う", async () => {
    const run = (extra: object, now = at("20:00")) => {
      const cal = new RecordingCalendar(new MemorySource([]));
      const args = { title: "x", from: "2026-12-10", to: "2026-12-23", time: "19:00", minutes: 30, energy: "LOW", ...extra };
      return executeTool("create_repeating", args, { calendar: cal, tz, now }) as Promise<Record<string, unknown>>;
    };
    // 2026-12-10 は木曜
    expect(await run({ weekdays: ["mon", "thu"] }, at("09:00"))).toMatchObject({ created: 4, moved: [], skipped: [] });
    expect(await run({ if_busy: "skip" })).toMatchObject({ created: 13, skipped: ["2026-12-10"] });
    expect(await run({})).toMatchObject({ created: 14, moved: ["2026-12-10T20:00+09:00"] });
    await expect(run({ to: "2027-12-10" })).rejects.toThrow("100件まで");
    await expect(run({ to: "2026-12-01" })).rejects.toThrow("from は to 以前");
  });
});
