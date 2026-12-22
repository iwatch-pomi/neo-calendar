import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { cleanupUser } from "../src/cleanup";

describe("アカウントを消したあとの後片付け", () => {
  beforeEach(() => void vi.spyOn(console, "error").mockImplementation(() => {}));
  afterEach(() => vi.restoreAllMocks());

  it("一時的な失敗はやり直す", async () => {
    let n = 0;
    await cleanupUser([{ name: "users", run: async () => { if (++n < 3) throw new Error("一時的"); } }], { waitMs: 0 });
    expect(n).toBe(3);
  });

  it("1つが失敗し続けても、ほかは終わらせてからエラーにする", async () => {
    const done: string[] = [];
    await expect(
      cleanupUser(
        [
          { name: "aiAccounts", run: () => Promise.reject(new Error("だめ")) },
          { name: "users", run: async () => { await new Promise((r) => setTimeout(r, 5)); done.push("users"); } },
        ],
        { waitMs: 0 },
      ),
    ).rejects.toThrow("aiAccounts");
    expect(done).toEqual(["users"]);
  });
});
