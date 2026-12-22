import { describe, expect, it } from "vitest";
import { costUsd, fitMaxTokens, worstCaseUsd } from "../src/pricing";
import { percentOfBudget, usageOf } from "../src/limits";

// 公式の料金（米ドル / 100万トークン）と同じに計算できているかを、手で計算した値と比べる
describe("AI の費用の計算", () => {
  it("Haiku 5.5：入力 $0.10・出力 $0.50・キャッシュ読み込み $0.01・書き込みは入力の1.25倍", () => {
    const usd = costUsd("claude-haiku-5-5", {
      input_tokens: 2_000,
      output_tokens: 1_000,
      cache_read_input_tokens: 4_000,
      cache_creation_input_tokens: 1_000,
    });
    // 2000×0.10 + 1000×0.50 + 4000×0.01 + 1000×0.10×1.25 = 200 + 500 + 40 + 125 = 865（÷100万）
    expect(usd).toBeCloseTo(0.000865, 9);
  });

  it("Haiku 5.5：1回の入力が10万トークンを超えると、すべての単価が5倍になる", () => {
    const short = costUsd("claude-haiku-5-5", { input_tokens: 100_000, output_tokens: 1_000 });
    expect(short).toBeCloseTo((100_000 * 0.1 + 1_000 * 0.5) / 1e6, 9);
    // キャッシュの読み込みも入力に数える（9万＋2万＝11万 > 10万）
    const long = costUsd("claude-haiku-5-5", {
      input_tokens: 90_000,
      cache_read_input_tokens: 20_000,
      output_tokens: 1_000,
    });
    expect(long).toBeCloseTo((90_000 * 0.5 + 20_000 * 0.05 + 1_000 * 2.5) / 1e6, 9);
    // 送る前の見積もりも、長いときは割増で計算する
    expect(worstCaseUsd("claude-haiku-5-5", 120_000, 1_000)).toBeCloseTo(
      (120_000 * 0.5 * 1.25 + 1_000 * 2.5) / 1e6,
      9,
    );
    expect(fitMaxTokens("claude-haiku-5-5", 120_000, 4_000, 1)).toBe(4_000);
  });

  it("Sonnet 5.5：入力 $2・出力 $10・キャッシュ読み込み $0.10（長さで割増しない）", () => {
    expect(costUsd("claude-sonnet-5-5", { input_tokens: 200_000, output_tokens: 1_000, cache_read_input_tokens: 10_000 })).toBeCloseTo(
      (200_000 * 2 + 1_000 * 10 + 10_000 * 0.1) / 1e6,
      9,
    );
  });

  it("表にないモデルは高めに見積もる", () => {
    expect(costUsd("claude-unknown-9", { input_tokens: 1_000, output_tokens: 1_000 })).toBeGreaterThan(
      costUsd("claude-opus-5-5", { input_tokens: 1_000, output_tokens: 1_000 }),
    );
  });

  it("画面の％：1回の費用 ÷ 1日の予算（ライトは $0.1）。残りは、今日と今月の少ないほう", () => {
    // 0.001ドル → 今日のAIの1%、0.0005ドル → 0.5%
    expect(percentOfBudget(0.001, "plus")).toBe(1);
    expect(percentOfBudget(0.0005, "plus")).toBe(0.5);
    // 合わせて 0.0015ドル使うと、今日の残りは 98%（切り捨て）
    expect(usageOf({ dayUsd: 0.0015, monthUsd: 0.0015 }, "plus").remainingPercent).toBe(98);
    // 今月の残りのほうが少なければ、そちらを出す（1.2ドルのうち 1.08ドル使用 → 残り10%）
    expect(usageOf({ dayUsd: 0, monthUsd: 1.08 }, "plus").remainingPercent).toBe(10);
    // 使い切ったら止まる
    expect(usageOf({ dayUsd: 0.1, monthUsd: 0.1 }, "plus").exhausted).toBe(true);
  });
});
