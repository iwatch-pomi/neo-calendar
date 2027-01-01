import { describe, expect, it } from "vitest";
import { categoryOf, durationLabel, fireTimes, normalizeOffsets, parsePushSettings, pushMessage } from "../src/push-plan";
import { at, block, tz } from "./helpers";

const settings = parsePushSettings({
  enabled: true,
  fixed: { enabled: true, offsets: [10] },
  flex: { enabled: true, offsets: [0] },
  google: { enabled: false, offsets: [10] },
  routine: { enabled: true, offsets: [60, 10] },
});
const hm = (ms: number) => new Date(ms).toISOString();

describe("通知の時刻（iPhone 版と同じ決まり）", () => {
  it("設定を読む。オフの種類は空、範囲外と重複は除く", () => {
    expect(settings).toEqual({ fixed: [10], flex: [0], google: [], routine: [10, 60] });
    expect(normalizeOffsets([10, 0, 10, -5, 1.5, "5", 99999, 1440])).toEqual([0, 10, 1440]);
    expect(normalizeOffsets([1, 2, 3, 4, 5, 6])).toHaveLength(5);
    expect(parsePushSettings(null)).toEqual({ fixed: [], flex: [], google: [], routine: [] });
  });

  it("予定の種類を見分ける", () => {
    const b = (extra: object) => categoryOf(block("a", "10:00", "11:00", extra));
    expect(b({ kind: "fixed" })).toBe("fixed");
    expect(b({ kind: "flex" })).toBe("flex");
    expect(b({ addonId: "routine", kind: "fixed" })).toBe("routine");
    expect(b({ addonId: "google_calendar", externalId: "x", kind: "fixed" })).toBe("google");
    // ラボカレで作って Google に追加した予定は、Google の予定ではない
    expect(b({ externalId: "x", kind: "fixed" })).toBe("fixed");
  });

  it("種類ごとの設定と、予定ごとの設定", () => {
    expect(fireTimes(block("a", "10:00", "11:00", { kind: "fixed" }), settings).map(hm)).toEqual([at("09:50").toISOString()]);
    expect(fireTimes(block("a", "10:00", "11:00", { kind: "fixed", notifyOffsets: [30, 0] }), settings)).toHaveLength(2);
    expect(fireTimes(block("a", "10:00", "11:00", { kind: "fixed", notifyOffsets: [] }), settings)).toEqual([]);
    expect(fireTimes(block("a", "10:00", "11:00", { status: "done" }), settings)).toEqual([]);
    expect(fireTimes(block("a", "10:00", "11:00", { status: "doing" }), settings)).toEqual([]);
  });
});

describe("通知の文（iPhone 版と同じ）", () => {
  const b = block("a", "10:40", "12:10", { title: "PCR" });
  it("当日・前日・もっと前", () => {
    expect(pushMessage(b, at("10:30").getTime(), tz)).toMatchObject({
      title: "PCR",
      body: "10分後に始まります · 10:40–12:10",
      lateBody: "12月10日(木) 10:40–12:10",
      day: "2026-12-10",
      tag: "a",
    });
    expect(pushMessage(b, at("10:40").getTime(), tz).body).toBe("今から · 10:40–12:10");
    expect(pushMessage(b, at("10:40", "2026-12-09").getTime(), tz).body).toBe("1日後に始まります · 明日 10:40–12:10");
    expect(pushMessage(b, at("10:40", "2026-12-08").getTime(), tz).body).toBe("2日後に始まります · 12月10日(木) 10:40–12:10");
  });
  it("名前がない・長すぎる", () => {
    expect(pushMessage({ ...b, title: " " }, 0, tz).title).toBe("予定");
    expect([...pushMessage({ ...b, title: "🧪".repeat(300) }, 0, tz).title]).toHaveLength(100);
  });
  it("長さの表示", () => {
    expect([5, 60, 90, 1440, 2880].map(durationLabel)).toEqual(["5分", "1時間", "1時間30分", "1日", "2日"]);
  });
});
