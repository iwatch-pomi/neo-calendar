import { describe, expect, it } from "vitest";
import { compactHistory, SUMMARY_PREFIX } from "../src/context-window";
import type { ChatMessage } from "../src/types";

const u = (content: string): ChatMessage => ({ role: "user", content });
const a = (content: string): ChatMessage => ({ role: "assistant", content });

describe("AI に渡す履歴（発言が1件ずつ消されていても、ユーザーの発言から始まる）", () => {
  it("短い履歴の先頭が AI の返事なら省く", () => {
    expect(compactHistory([a("1"), a("2"), u("3"), a("4")])).toEqual([u("3"), a("4")]);
    expect(compactHistory([a("1")])).toEqual([]);
    expect(compactHistory([])).toEqual([]);
  });

  it("そのままでよい履歴は変えない", () => {
    const h = [u("1"), a("2"), u("3")];
    expect(compactHistory(h)).toEqual(h);
  });

  it("長い履歴は、要約（ユーザーの発言）から始まる", () => {
    const h = compactHistory([a("1"), a("2"), a("3"), a("4"), a("5"), a("6")]);
    expect(h[0].role).toBe("user");
    expect(h[0].content).toContain(SUMMARY_PREFIX);
  });
});
