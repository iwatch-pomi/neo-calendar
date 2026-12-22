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

  it("今ある予定を変える・消す依頼を、新しい予定にしない（AI に任せる）", () => {
    for (const s of [
      "会議を1時間ずらして",
      "会議を30分遅らせて",
      "レポートを30分早めて",
      "会議1時間を消して",
      "14時の会議を消して1時間",
      "明日の会議を30分延長",
      "明日の会議を15時に変更して 1時間",
      "ゼミを2時間に伸ばして",
      "昼休みを30分に減らして",
      "今日の会議を1時間キャンセル",
      "30分休憩を取り消して",
      "明日の会議1時間を今日に",
      "1時間後に会議",
      "講義の30分前に復習",
      "21時まで勉強2時間",
      "14時までにレポート1時間",
      "明々後日 会議1時間",
      "15分前倒し",
      "0分延長",
    ]) {
      expect(parseCommand(s), s).toBeNull();
    }
  });

  it("新しい予定を1つ入れる依頼は、これまでどおりアプリで読む", () => {
    expect(parseCommand("14時から会議1時間")).toEqual({ kind: "add", title: "会議", minutes: 60, day: 0, time: { h: 14, m: 0 } });
    expect(parseCommand("明日 資料作成 2時間")).toEqual({ kind: "add", title: "資料作成", minutes: 120, day: 1 });
    expect(parseCommand("15:00から90分、課題を入れて")).toEqual({ kind: "add", title: "課題", minutes: 90, day: 0, time: { h: 15, m: 0 } });
    expect(parseCommand("午後3時から散歩30分")).toEqual({ kind: "add", title: "散歩", minutes: 30, day: 0, time: { h: 15, m: 0 } });
    expect(parseCommand("30分休憩したい")).toEqual({ kind: "add", title: "休憩", minutes: 30, day: 0 });
    expect(parseCommand("1時間半の映画を明後日に入れて")).toEqual({ kind: "add", title: "映画", minutes: 90, day: 2 });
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
