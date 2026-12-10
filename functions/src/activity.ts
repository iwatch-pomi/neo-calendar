// AI を介さない操作（［元に戻す］など）を、チャット履歴に「操作の記録」として残すときの印。
// 記録はアプリ（Flutter）が users/{uid}/aiMessages に user として書き込む。
// AI は次の依頼でこの記録を読むので、取り消した予定を勝手に入れ直したりしない

export const ACTIVITY_PREFIX = "［操作の記録］";

export function isActivity(content: string): boolean {
  return content.startsWith(ACTIVITY_PREFIX);
}
