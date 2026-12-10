import { describe, expect, it } from "vitest";
import { AI_PLANS, PAID_PLANS, PLANS, allowedMode, canUse, hasAi, highestPlan, toPlan } from "../src/plans";

describe("プラン", () => {
  it("AI はライトだけ。最大モード（Opus）を使えるプランは今は無い", () => {
    expect(PLANS.none.modes).toEqual([]);
    expect(PLANS.none.monthlyUsd).toBe(0);
    expect(canUse("plus", "boost")).toBe(true);
    expect(canUse("plus", "max")).toBe(false);
    expect(allowedMode("plus", "max")).toBe("boost");
    expect(allowedMode("mini", "normal")).toBe("save");
  });

  it("値段は ミニ150円・ライト480円", () => {
    expect(PAID_PLANS.map((p) => PLANS[p].priceYen)).toEqual([150, 480]);
  });

  it("Googleカレンダー連携はすべての有料プランで使える。ミニは AI なし", () => {
    for (const p of PAID_PLANS) expect(PLANS[p].googleCalendar, p).toBe(true);
    expect(PLANS.none.googleCalendar).toBe(false);
    expect(hasAi("mini")).toBe(false);
    expect(PLANS.mini.monthlyUsd).toBe(0);
    expect(PLANS.mini.briefsPerDay).toBe(0);
    expect(AI_PLANS.every(hasAi)).toBe(true);
    expect(PAID_PLANS.filter(hasAi)).toEqual(AI_PLANS);
  });

  it("為替1ドル200円・API の3割値上げ・App Store の手数料30%でも、AI を上限まで使われて赤字にならない", () => {
    for (const p of PAID_PLANS) {
      const revenueUsd = (PLANS[p].priceYen * 0.7) / 200;
      expect(PLANS[p].monthlyUsd * 1.3, p).toBeLessThan(revenueUsd);
    }
  });

  it("1日の予算は、月の予算÷30より多い（使わない日の分を回せる）", () => {
    for (const p of AI_PLANS) expect(PLANS[p].dailyUsd).toBeGreaterThan(PLANS[p].monthlyUsd / 30);
  });

  it("エンタイトルメントから、いちばん上のプランを選ぶ", () => {
    expect(highestPlan(["plus", "unknown"])).toBe("plus");
    expect(highestPlan(["pro"])).toBe("none");
    expect(highestPlan(["mini", "plus"])).toBe("plus");
    expect(highestPlan(["mini"])).toBe("mini");
    expect(highestPlan([])).toBe("none");
    expect(toPlan("gold")).toBe("none");
  });
});
