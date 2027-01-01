import type { NeoBlock } from "./calendar";
import { addDays, localDateString, localTime } from "./time";

// 予定の通知を、いつ・どんな文で出すかを決める（計算だけ。送るのは web-push.ts）。
// 決まりは iPhone 版（lib/features/notifications/notification_planner.dart・notification_settings.dart）と同じ。

const MINUTE = 60_000;

/** いちばん前の通知（7日前まで） */
export const MAX_OFFSET_MINUTES = 7 * 1440;
/** 1種類につき設定できるタイミングの数 */
const MAX_OFFSETS = 5;

export const PUSH_CATEGORIES = ["fixed", "flex", "google", "routine"] as const;
export type PushCategory = (typeof PUSH_CATEGORIES)[number];
/** 予定の種類ごとの「何分前か」。通知しない種類は空 */
export type PushSettings = Record<PushCategory, number[]>;

/** 範囲外を除き、重複をなくして小さい順に並べる */
export function normalizeOffsets(raw: unknown): number[] {
  if (!Array.isArray(raw)) return [];
  const valid = raw.filter((o): o is number => Number.isInteger(o) && o >= 0 && o <= MAX_OFFSET_MINUTES);
  return [...new Set(valid)].sort((a, b) => a - b).slice(0, MAX_OFFSETS);
}

/** アプリの設定（{fixed: {enabled, offsets}, …}）を読む */
export function parsePushSettings(raw: unknown): PushSettings {
  const all = (raw ?? {}) as Record<string, { enabled?: unknown; offsets?: unknown } | undefined>;
  const read = (c: PushCategory) => (all[c]?.enabled === true ? normalizeOffsets(all[c]?.offsets) : []);
  return { fixed: read("fixed"), flex: read("flex"), google: read("google"), routine: read("routine") };
}

/** 通知を決めるのに使う、予定の一部 */
export type PushBlock = Pick<
  NeoBlock,
  "id" | "title" | "start" | "end" | "kind" | "status" | "addonId" | "externalId" | "notifyOffsets"
>;

export function categoryOf(b: PushBlock): PushCategory {
  if (b.addonId === "routine") return "routine";
  if (b.externalId != null && b.addonId === "google_calendar") return "google";
  return b.kind === "fixed" ? "fixed" : "flex";
}

/** この予定の通知の時刻（ミリ秒）。予定ごとの設定があればそれを使う。完了した予定・始めた予定は通知しない */
export function fireTimes(b: PushBlock, settings: PushSettings): number[] {
  if (b.status !== "planned") return [];
  const offsets = b.notifyOffsets ? normalizeOffsets(b.notifyOffsets) : settings[categoryOf(b)];
  return offsets.map((o) => b.start.getTime() - o * MINUTE);
}

/** 通知の中身。送るのが遅れても正しく読めるよう、「10分後に」を使わない文（lateBody）も入れておく */
export type PushMessage = {
  title: string;
  body: string;
  lateBody: string;
  /** 本来の通知の時刻 */
  at: number;
  /** 同じ予定の前の通知と置き換えるための印 */
  tag: string;
  /** 予定の日。通知を押したらこの日を開く */
  day: string;
};

export function pushMessage(b: PushBlock, at: number, tz: string): PushMessage {
  const range = `${localTime(b.start, tz)}–${localTime(b.end, tz)}`;
  const day = localDateString(b.start, tz);
  const firedOn = localDateString(new Date(at), tz);
  const dated = `${dayLabel(day)} ${range}`;
  const when = day === firedOn ? range : day === addDays(firedOn, 1) ? `明日 ${range}` : dated;
  const minutes = Math.round((b.start.getTime() - at) / MINUTE);
  return {
    title: clip(b.title.trim() || "予定", 100),
    body: minutes <= 0 ? `今から · ${when}` : `${durationLabel(minutes)}後に始まります · ${when}`,
    lateBody: dated,
    at,
    tag: b.id,
    day,
  };
}

/** 「10分」「1時間30分」「2日」 */
export function durationLabel(minutes: number): string {
  if (minutes % 1440 === 0) return `${minutes / 1440}日`;
  if (minutes < 60) return `${minutes}分`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `${h}時間` : `${h}時間${m}分`;
}

/** 「12月1日(火)」 */
function dayLabel(date: string): string {
  const [y, m, d] = date.split("-").map(Number);
  return `${m}月${d}日(${"日月火水木金土"[new Date(Date.UTC(y, m - 1, d)).getUTCDay()]})`;
}

/** 長すぎる文は切る（送れる大きさに上限があるため）。絵文字の途中では切らない */
function clip(s: string, max: number): string {
  const chars = [...s];
  return chars.length > max ? `${chars.slice(0, max - 1).join("")}…` : s;
}
