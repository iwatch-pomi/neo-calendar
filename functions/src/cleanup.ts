/** アカウントを消したあとの後片付けの1つ */
export type CleanupTask = { name: string; run: () => Promise<unknown> };

/**
 * アカウントを消したあとの後片付けをする。
 * 1つが失敗しても、ほかは最後まで行う。失敗したものは少し待ってやり直し、それでもだめなら
 * どれが残ったかをエラーにする（Cloud Functions のログで気づけるように。uid などの個人の情報は書かない）
 */
export async function cleanupUser(tasks: CleanupTask[], opts: { tries?: number; waitMs?: number } = {}): Promise<void> {
  const { tries = 3, waitMs = 2000 } = opts;
  const failed: string[] = [];
  await Promise.all(
    tasks.map(async (task) => {
      for (let i = 1; ; i++) {
        try {
          await task.run();
          return;
        } catch (err) {
          console.error(`アカウントの後片付け（${task.name}）に失敗しました（${i}回目）`, err);
          if (i >= tries) {
            failed.push(task.name);
            return;
          }
          await new Promise((resolve) => setTimeout(resolve, waitMs * i));
        }
      }
    }),
  );
  if (failed.length) throw new Error(`アカウントの後片付けが終わりませんでした：${failed.join("、")}`);
}
