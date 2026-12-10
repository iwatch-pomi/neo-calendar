import { describe, expect, it } from "vitest";
import { RecordingCalendar } from "../src/calendar";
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
});
