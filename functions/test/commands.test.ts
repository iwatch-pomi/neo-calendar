import { describe, expect, it } from "vitest";
import { RecordingCalendar } from "../src/calendar";
import { parseCommand, runCommand } from "../src/commands";
import { at, block, source, tz } from "./helpers";

const interrupt = { start: "now" as const, mode: "slide" as const };

describe("節約モード（AI を使わない処理）", () => {
  it("決まった形の依頼を読む", () => {
    expect(parseCommand("15分延長")).toEqual({ kind: "extend", minutes: 15 });
    expect(parseCommand("今のをスキップ")).toEqual({ kind: "skip" });
    expect(parseCommand("来週の予定を全部見直して？")).toBeNull();
  });

  it("延長は、今のずらせる予定を延ばし、後ろのずらせる予定だけをずらす", async () => {
    const cal = new RecordingCalendar(
      source([block("作業", "09:00", "10:00"), block("会議", "13:00", "14:00", { kind: "fixed" }), block("後", "10:00", "11:00")]),
    );
    const reply = await runCommand({ kind: "extend", minutes: 30 }, cal, { tz, now: at("09:30"), interrupt });
    expect(reply).toBeTruthy();
    const list = await cal.list(at("00:00"), at("23:59"));
    expect(list.find((b) => b.id === "作業")!.end).toBe(at("10:30").toISOString());
    expect(list.find((b) => b.id === "後")!.start).toBe(at("10:30").toISOString());
    expect(list.find((b) => b.id === "会議")!.start).toBe(at("13:00").toISOString());
  });

  it("今がずらせない予定なら、スキップしない", async () => {
    const cal = new RecordingCalendar(source([block("会議", "09:00", "10:00", { kind: "fixed" })]));
    const reply = await runCommand({ kind: "skip" }, cal, { tz, now: at("09:30"), interrupt });
    expect(reply).toContain("ずらせない予定");
    expect(cal.ops).toEqual([]);
  });
});
