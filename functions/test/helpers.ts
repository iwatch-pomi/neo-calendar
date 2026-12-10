import { MemorySource, type NeoBlock, type NeoTodo } from "../src/calendar";

export const tz = "Asia/Tokyo";
export const date = "2026-12-10";
/** 2026-12-10 の日本時間 hh:mm */
export const at = (hm: string, d = date) => new Date(`${d}T${hm}:00+09:00`);

export function block(id: string, start: string, end: string, extra: Partial<NeoBlock> = {}): NeoBlock {
  return { id, title: id, start: at(start), end: at(end), kind: "flex", status: "planned", ...extra };
}

export function todo(id: string, extra: Partial<NeoTodo> = {}): NeoTodo {
  return { id, title: id, estimateMin: 30, priority: 1, scheduledBlockId: null, done: false, ...extra };
}

export const source = (blocks: NeoBlock[] = [], todos: NeoTodo[] = []) => new MemorySource(blocks, todos);
