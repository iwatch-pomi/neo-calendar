import type Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { applyInterrupt } from "./interrupt";
import type { RecordingCalendar } from "./calendar";
import { freeSlots, overlapping, planShift } from "./slots";
import type { Block } from "./types";
import {
  SLOT_MINUTES,
  addDays,
  addMinutes,
  dayRange,
  localDateString,
  minutesBetween,
  parseTimeInput,
  snapToSlot,
  toLocalIso,
  zonedToUtc,
} from "./time";

/** 空き枠を計算する1日の時間帯（ローカル時刻） */
const DAY_START_HOUR = 7;
const SLOT_MS = SLOT_MINUTES * 60_000;
const MAX_RANGE_DAYS = 14;
const MAX_TITLE = 100;
/** create_repeating で一度に作れる予定の数の上限 */
export const MAX_REPEAT = 100;
/** create_repeating で、別の時間に移すときに使う時間帯の終わり（ローカル時刻） */
const DAY_END_HOUR = 23;
const WEEKDAYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] as const;
/** get_schedule で返す受信箱の ToDo の数の上限 */
const MAX_INBOX = 20;

const dateStr = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);
const energy = z.enum(["HIGH", "MEDIUM", "LOW"]);
const minutes = z.number().int().min(SLOT_MINUTES).max(8 * 60);

const schemas = {
  get_schedule: z.object({
    from: dateStr.describe("開始日 YYYY-MM-DD（ローカル）"),
    to: dateStr.describe("終了日 YYYY-MM-DD（この日を含む）"),
  }),
  create_blocks: z.object({
    blocks: z
      .array(
        z.object({
          title: z.string().min(1).max(100).describe("具体的なアクション名"),
          start: z.string().describe("開始時刻。オフセット付き ISO（例: 2026-10-26T13:00+09:00）"),
          minutes: minutes.describe("長さ（分）。15の倍数"),
          energy: energy.describe("必要な集中度"),
          todo_id: z.string().optional().describe("受信箱の ToDo を予定に入れるときは、その ToDo の id"),
        }),
      )
      .min(1)
      .max(20),
  }),
  create_repeating: z.object({
    title: z.string().min(1).max(100).describe("具体的なアクション名"),
    from: dateStr.describe("最初の日 YYYY-MM-DD（ローカル）"),
    to: dateStr.describe("最後の日 YYYY-MM-DD（この日を含む）"),
    time: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/).describe("開始時刻 HH:mm（ローカル）"),
    minutes: minutes.describe("長さ（分）。15の倍数"),
    energy: energy.describe("必要な集中度"),
    weekdays: z.array(z.enum(WEEKDAYS)).min(1).optional().describe("入れる曜日。省略すると毎日"),
    if_busy: z
      .enum(["move", "skip"])
      .default("move")
      .describe("その時間がふさがっている日の扱い。move＝同じ日のいちばん近い空き時間に入れる、skip＝その日は入れない"),
  }),
  update_block: z.object({
    id: z.string(),
    title: z.string().min(1).max(100).optional(),
    start: z.string().optional().describe("新しい開始時刻。長さは保ったまま動く"),
    minutes: minutes.optional().describe("新しい長さ（分）"),
  }),
  delete_block: z.object({ id: z.string() }),
  shift_following: z.object({
    from: z.string().describe("この時刻以降に始まるAIブロックが対象（オフセット付き ISO）"),
    minutes: z.number().int().min(-8 * 60).max(8 * 60).describe("ずらす分数。正で後ろ倒し、負で前倒し。15の倍数"),
  }),
  interrupt: z.object({
    title: z.string().min(1).max(100).describe("割り込む予定の名前"),
    minutes: minutes.describe("長さ（分）。15の倍数に切り上げる"),
    start: z.enum(["now", "after_current"]).describe("now＝次の15分の区切りから、after_current＝今進行中の予定が終わってから"),
    mode: z
      .enum(["slide", "trim"])
      .describe("slide＝後ろのAIブロックを割り込みの分だけ後ろ倒し、trim＝重なったAIブロックだけを削る（後ろはそのまま）"),
  }),
};

type ToolName = keyof typeof schemas;

const descriptions: Record<ToolName, string> = {
  get_schedule:
    "指定期間の予定と空き枠（15分単位）と、受信箱の ToDo（まだ予定に入れていないもの）を返す。予定を書き込む前に必ず呼ぶ。ai=true は「ずらせる予定」（動かせる）、ai=false は「ずらせない予定」・Googleカレンダーから取り込んだ予定・完了した予定（動かせない）。done=true は完了済み。",
  create_blocks:
    "ずらせる予定をまとめて作成する。開始は15分刻みに、長さは15の倍数に丸められる。受信箱の ToDo を入れるときは todo_id を付ける（ToDo が予定に入った状態になる）。",
  create_repeating:
    `同じ予定を、期間の毎日または決まった曜日に、ずらせる予定としてまとめて作る（一度に${MAX_REPEAT}件まで）。ほかの予定と重なる日は、自動で近い空き時間に移すか飛ばす。`,
  update_block: "ずらせる予定（ai=true）のタイトル・開始時刻・長さを変える。",
  delete_block: "ずらせる予定（ai=true）を削除する。ToDo から入れた予定なら、その ToDo は受信箱に戻る。",
  shift_following:
    "指定時刻以降・同じ日のうちに始まる、ずらせる予定をまとめて前後にずらす。延長・遅れのときに使う。ずらせない予定と完了した予定は動かない。",
  interrupt:
    "今（または今の予定の直後）から予定を割り込ませる。進行中のずらせる予定は切って残りを「（続き）」にし、後ろのずらせる予定をずらす（slide）か、重なった分だけ削る（trim）。ずらせない予定は動かない。",
};

export const toolDefinitions: Anthropic.Beta.BetaTool[] = (Object.keys(schemas) as ToolName[]).map((name) => {
  const input_schema = z.toJSONSchema(schemas[name]) as Record<string, unknown>;
  delete input_schema.$schema;
  return {
    name,
    description: descriptions[name],
    input_schema: input_schema as Anthropic.Beta.BetaTool.InputSchema,
  };
});

export type ToolContext = { calendar: RecordingCalendar; tz: string; now: Date };

export class ToolError extends Error {}

/** tool を実行して、AI に返す JSON（文字列化する前のオブジェクト）を返す */
export async function executeTool(name: string, rawInput: unknown, ctx: ToolContext): Promise<unknown> {
  if (!(name in schemas)) throw new ToolError(`未知のツール: ${name}`);
  const parsed = schemas[name as ToolName].safeParse(rawInput);
  if (!parsed.success) throw new ToolError(`入力が不正です: ${z.prettifyError(parsed.error)}`);
  const input = parsed.data;

  switch (name as ToolName) {
    case "get_schedule":
      return getSchedule(input as z.infer<typeof schemas.get_schedule>, ctx);
    case "create_blocks":
      return createBlocks(input as z.infer<typeof schemas.create_blocks>, ctx);
    case "create_repeating":
      return createRepeating(input as z.infer<typeof schemas.create_repeating>, ctx);
    case "update_block":
      return updateBlock(input as z.infer<typeof schemas.update_block>, ctx);
    case "delete_block":
      return deleteBlock(input as z.infer<typeof schemas.delete_block>, ctx);
    case "shift_following":
      return shiftFollowing(input as z.infer<typeof schemas.shift_following>, ctx);
    case "interrupt":
      return interrupt(input as z.infer<typeof schemas.interrupt>, ctx);
  }
}

function view(b: Block, tz: string) {
  return {
    id: b.id,
    // 招待された予定のタイトルはほかの人が書けるので、長すぎるもの（AI への指示の埋め込み・費用の増加）は切る
    title: b.title.slice(0, MAX_TITLE),
    start: b.allDay ? b.start.slice(0, 10) : toLocalIso(new Date(b.start), tz),
    end: b.allDay ? b.end.slice(0, 10) : toLocalIso(new Date(b.end), tz),
    minutes: b.allDay ? undefined : minutesBetween(new Date(b.start), new Date(b.end)),
    ai: b.ai,
    done: b.done || undefined,
    todo: b.todoId ? true : undefined,
    allDay: b.allDay || undefined,
  };
}

async function getSchedule(input: { from: string; to: string }, { calendar, tz, now }: ToolContext) {
  const days: string[] = [];
  for (let d = input.from; d <= input.to && days.length < MAX_RANGE_DAYS; d = addDays(d, 1)) days.push(d);
  if (!days.length) throw new ToolError("from は to 以前の日付にしてください");

  const start = dayRange(days[0], tz).start;
  const end = dayRange(days[days.length - 1], tz).end;
  const blocks = await calendar.list(start, end);

  const inbox = (await calendar.inbox()).slice(0, MAX_INBOX).map((t) => ({
    id: t.id,
    title: t.title.slice(0, MAX_TITLE),
    minutes: t.estimateMin,
    priority: (["LOW", "MEDIUM", "HIGH"] as const)[Math.max(0, Math.min(2, t.priority))],
    due: t.due ? localDateString(new Date(t.due), tz) : undefined,
  }));
  return {
    inbox,
    days: days.map((date) => {
      const range = dayRange(date, tz);
      const inDay = blocks.filter((b) =>
        b.allDay ? b.start.slice(0, 10) === date : new Date(b.start) < range.end && new Date(b.end) > range.start,
      );
      // 今日なら「今」以降、それ以外は朝 DAY_START_HOUR 時以降の空きを出す
      let freeFrom = zonedToUtc(date, DAY_START_HOUR, 0, tz);
      if (now > freeFrom) freeFrom = ceilToSlot(now);
      const free = freeFrom < range.end ? freeSlots(inDay, freeFrom, range.end) : [];
      return {
        date,
        events: inDay.map((b) => view(b, tz)),
        free: free.map((s) => ({
          start: toLocalIso(s.start, tz),
          end: toLocalIso(s.end, tz),
          minutes: minutesBetween(s.start, s.end),
        })),
      };
    }),
  };
}

async function createBlocks(input: z.infer<typeof schemas.create_blocks>, { calendar, tz }: ToolContext) {
  const prepared = input.blocks.map((b) => {
    const start = parseStart(b.start, tz);
    return { ...b, start, end: addMinutes(start, roundMinutes(b.minutes)) };
  });
  const from = new Date(Math.min(...prepared.map((b) => b.start.getTime())));
  const to = new Date(Math.max(...prepared.map((b) => b.end.getTime())));
  const existing = await calendar.list(from, to);

  const created = [];
  const warnings: string[] = [];
  for (const b of prepared) {
    const clash = overlapping(existing, b.start, b.end);
    if (clash.length) warnings.push(`「${b.title}」が ${clash.map((c) => `「${c.title}」`).join("、")} と重なっています`);
    const block = await calendar.create({
      title: b.title,
      start: b.start.toISOString(),
      end: b.end.toISOString(),
      energy: b.energy,
      todoId: b.todo_id,
    });
    existing.push(block);
    created.push(view(block, tz));
  }
  return { created, warnings };
}

async function createRepeating(input: z.infer<typeof schemas.create_repeating>, { calendar, tz, now }: ToolContext) {
  if (input.to < input.from) throw new ToolError("from は to 以前の日付にしてください");
  const weekday = (d: string) => WEEKDAYS[new Date(`${d}T00:00:00Z`).getUTCDay()];
  const days: string[] = [];
  for (let d = input.from; d <= input.to; d = addDays(d, 1)) {
    if (input.weekdays && !input.weekdays.includes(weekday(d))) continue;
    days.push(d);
    if (days.length > MAX_REPEAT) throw new ToolError(`一度に作れるのは${MAX_REPEAT}件までです。期間を短くしてください`);
  }
  if (!days.length) throw new ToolError("その期間に、入れる曜日がありません");

  const minutes = roundMinutes(input.minutes);
  const [hour, minute] = input.time.split(":").map(Number);
  const existing = await calendar.list(dayRange(days[0], tz).start, addMinutes(dayRange(days[days.length - 1], tz).end, minutes));

  let count = 0;
  const moved: string[] = [];
  const skipped: string[] = [];
  for (const day of days) {
    const wanted = snapToSlot(zonedToUtc(day, hour, minute, tz));
    let start: Date | null = wanted;
    if (wanted < now || overlapping(existing, wanted, addMinutes(wanted, minutes)).length) {
      start = input.if_busy === "move" ? nearestFree(existing, day, wanted, minutes, tz, now) : null;
      if (start) moved.push(toLocalIso(start, tz));
    }
    if (!start) {
      skipped.push(day);
      continue;
    }
    existing.push(
      await calendar.create({
        title: input.title,
        start: start.toISOString(),
        end: addMinutes(start, minutes).toISOString(),
        energy: input.energy,
      }),
    );
    count++;
  }
  // 1件ずつは返さない（AI に読ませる量＝費用を増やさないため。画面のカードには全部出る）
  return { created: count, first: days[0], last: days[days.length - 1], time: input.time, minutes, moved, skipped };
}

/** その日の DAY_START_HOUR〜DAY_END_HOUR 時で、wanted にいちばん近い、minutes 分入る空き時間の開始。無ければ null */
function nearestFree(blocks: Block[], day: string, wanted: Date, minutes: number, tz: string, now: Date): Date | null {
  const open = zonedToUtc(day, DAY_START_HOUR, 0, tz);
  const from = now > open ? ceilToSlot(now) : open;
  const to = zonedToUtc(day, DAY_END_HOUR, 0, tz);
  if (from >= to) return null;
  let best: Date | null = null;
  for (const s of freeSlots(blocks, from, to, minutes)) {
    const first = ceilToSlot(s.start);
    const last = new Date(Math.floor(addMinutes(s.end, -minutes).getTime() / SLOT_MS) * SLOT_MS);
    if (last < first) continue;
    const at = new Date(Math.min(Math.max(wanted.getTime(), first.getTime()), last.getTime()));
    if (!best || Math.abs(at.getTime() - wanted.getTime()) < Math.abs(best.getTime() - wanted.getTime())) best = at;
  }
  return best;
}

async function updateBlock(input: z.infer<typeof schemas.update_block>, { calendar, tz }: ToolContext) {
  const block = await requireAiBlock(calendar, input.id);
  const oldStart = new Date(block.start);
  const duration = input.minutes ? roundMinutes(input.minutes) : minutesBetween(oldStart, new Date(block.end));
  const start = input.start ? parseStart(input.start, tz) : oldStart;
  const end = addMinutes(start, duration);
  const updated = await calendar.update(block, {
    title: input.title,
    start: start.toISOString(),
    end: end.toISOString(),
  });
  return { updated: view(updated, tz) };
}

async function deleteBlock(input: { id: string }, { calendar, tz }: ToolContext) {
  const block = await requireAiBlock(calendar, input.id);
  await calendar.remove(block);
  return { deleted: view(block, tz) };
}

async function shiftFollowing(input: z.infer<typeof schemas.shift_following>, { calendar, tz }: ToolContext) {
  if (input.minutes === 0 || input.minutes % SLOT_MINUTES !== 0) throw new ToolError("minutes は0以外の15の倍数にしてください");
  const from = parseTime(input.from, tz);
  const dayEnd = dayRange(localDateString(from, tz), tz).end;
  // 後ろ倒しで日をまたぐ予定との重なりも見たいので、少し先まで取得する
  const blocks = await calendar.list(addMinutes(from, -8 * 60), addMinutes(dayEnd, 8 * 60));
  const plan = planShift(blocks, from, input.minutes, dayEnd);

  const moved = [];
  for (const p of plan) {
    const updated = await calendar.update(p.block, { start: p.start.toISOString(), end: p.end.toISOString() });
    moved.push(view(updated, tz));
  }

  const fixed = blocks.filter((b) => !b.ai);
  const warnings = plan.flatMap((p) => {
    const clash = overlapping(fixed, p.start, p.end);
    return clash.length ? [`「${p.block.title}」が ${clash.map((c) => `「${c.title}」`).join("、")} と重なりました`] : [];
  });
  const overflow = plan.filter((p) => p.end > dayEnd).map((p) => `「${p.block.title}」が日付をまたぎました`);
  return { moved, warnings: [...warnings, ...overflow] };
}

async function interrupt(input: z.infer<typeof schemas.interrupt>, { calendar, tz, now }: ToolContext) {
  const r = await applyInterrupt(calendar, { ...input, minutes: roundMinutes(input.minutes), tz, now });
  return {
    created: view(r.block, tz),
    moved: r.moved,
    trimmed: r.trimmed,
    deleted: r.deleted,
    continued: r.continued,
    warnings: r.warnings,
  };
}

async function requireAiBlock(calendar: RecordingCalendar, id: string): Promise<Block> {
  const block = await calendar.get(id);
  if (!block) throw new ToolError(`予定が見つかりません: ${id}`);
  if (block.done) throw new ToolError(`「${block.title}」は完了した予定なので変更できません`);
  if (!block.ai) throw new ToolError(`「${block.title}」はずらせない予定なので変更できません`);
  return block;
}

function parseTime(value: string, tz: string): Date {
  const date = parseTimeInput(value, tz);
  if (!date) throw new ToolError(`時刻の形式が不正です: ${value}`);
  return date;
}

function parseStart(value: string, tz: string): Date {
  return snapToSlot(parseTime(value, tz));
}

function roundMinutes(m: number): number {
  return Math.max(SLOT_MINUTES, Math.ceil(m / SLOT_MINUTES) * SLOT_MINUTES);
}

function ceilToSlot(date: Date): Date {
  return new Date(Math.ceil(date.getTime() / SLOT_MS) * SLOT_MS);
}
