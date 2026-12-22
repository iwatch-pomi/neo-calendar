import type { Block, BlockInput, BlockPatch, InboxTodo } from "./types";

// ラボカレの予定（users/{uid}/blocks）を AI が読み書きするための層。
// AI の変更は Firestore に直接書かず、メモリ上に重ねて記録し、最後に「変更の差分（ChangeSet）」としてアプリに返す。
// アプリはそれを自分の apply で反映するので、［元に戻す］・Googleカレンダーへの反映もいつもどおり動く

/** AI アシスタントのアドオン ID（AI が作った予定の addonId にも入れる） */
export const AI_ADDON_ID = "ai_assistant";

/** ラボカレの Block（Firestore のドキュメントの形。日時は Date） */
export type NeoBlock = {
  id: string;
  title: string;
  start: Date;
  end: Date;
  kind: "fixed" | "flex";
  status: "planned" | "doing" | "done";
  todoId?: string | null;
  addonId?: string | null;
  groupId?: string | null;
  externalId?: string | null;
  externalCalendarId?: string | null;
  colorValue?: number | null;
  note?: string;
  /** この予定だけの通知（予定の何分前か）。null なら種類ごとの設定、空なら通知しない */
  notifyOffsets?: number[] | null;
};

export type NeoTodo = {
  id: string;
  title: string;
  estimateMin: number;
  due?: Date | null;
  priority: number;
  scheduledBlockId?: string | null;
  done: boolean;
  createdAt?: Date | null;
};

/** 予定と ToDo の読み出し元（本番は Firestore、テストはメモリ） */
export interface CalendarSource {
  /** [from, to) にかかる予定 */
  listBlocks(from: Date, to: Date): Promise<NeoBlock[]>;
  getBlock(id: string): Promise<NeoBlock | null>;
  /** まだ予定に入れていない、終わっていない ToDo */
  listInboxTodos(): Promise<NeoTodo[]>;
  getTodo(id: string): Promise<NeoTodo | null>;
  newId(): string;
}

/** アドオン「Googleカレンダー連携」の ID（アプリの googleCalendarAddonId と同じ） */
export const GOOGLE_ADDON_ID = "google_calendar";

/**
 * Googleカレンダーから取り込んだ予定か。
 * ラボカレで作って Google に追加した予定も externalId を持つが、addonId が違うので含めない
 * （アプリの isImportedFromGoogle と同じ決め方）。
 */
export function isFromGoogle(b: NeoBlock): boolean {
  return !!b.externalId && b.addonId === GOOGLE_ADDON_ID;
}

/** AI が動かせる予定か：ずらせる予定で、Google から取り込んだものでも、完了したものでもない */
export function isAiEditable(b: NeoBlock): boolean {
  return b.kind === "flex" && !isFromGoogle(b) && b.status !== "done";
}

/** Googleカレンダーから取り込んだ予定は、タイトルを AI に送らない（Google のユーザーデータは時間帯だけを使う） */
export const EXTERNAL_TITLE = "予定あり（Googleカレンダー）";

export function toAiBlock(b: NeoBlock): Block {
  return {
    id: b.id,
    title: isFromGoogle(b) ? EXTERNAL_TITLE : b.title,
    start: b.start.toISOString(),
    end: b.end.toISOString(),
    ai: isAiEditable(b),
    ...(b.status === "done" ? { done: true } : {}),
    ...(b.todoId ? { todoId: b.todoId } : {}),
  };
}

export function toInboxTodo(t: NeoTodo): InboxTodo {
  return {
    id: t.id,
    title: t.title,
    estimateMin: t.estimateMin,
    priority: t.priority,
    ...(t.due ? { due: t.due.toISOString() } : {}),
  };
}

export type Operation = { kind: "create" | "update" | "delete"; blockId: string; before: Block | null; after: Block | null };

/** アプリに返す変更（Dart の ChangeSet と同じ形。日時は ISO 文字列） */
export type ChangeSetJson = {
  upsertBlocks: Record<string, unknown>[];
  deleteBlockIds: string[];
  upsertTodos: Record<string, unknown>[];
};

/** 結果カードに出す1件 */
export type ChangeItem = { id: string; kind: Operation["kind"]; title: string; start: string; end: string };

/**
 * 変更を記録しながら行うカレンダー。読み出しは source、書き込みはメモリに重ねる。
 * 1回の依頼の中では、前の操作の結果がそのあとの読み出しに反映される
 */
export class RecordingCalendar {
  readonly ops: Operation[] = [];
  /** id → 変更後の予定（null は削除） */
  private overlay = new Map<string, NeoBlock | null>();
  private todos = new Map<string, NeoTodo>();

  constructor(private source: CalendarSource) {}

  async list(from: Date, to: Date): Promise<Block[]> {
    const base = await this.source.listBlocks(from, to);
    const byId = new Map(base.map((b) => [b.id, b]));
    for (const [id, b] of this.overlay) {
      if (b === null) byId.delete(id);
      else if (b.end > from && b.start < to) byId.set(id, b);
      else byId.delete(id);
    }
    return [...byId.values()].map(toAiBlock).sort((a, b) => a.start.localeCompare(b.start));
  }

  async get(id: string): Promise<Block | null> {
    const raw = await this.raw(id);
    return raw ? toAiBlock(raw) : null;
  }

  async inbox(): Promise<InboxTodo[]> {
    const list = await this.source.listInboxTodos();
    return list
      .map((t) => this.todos.get(t.id) ?? t)
      .filter((t) => !t.done && !t.scheduledBlockId)
      .map(toInboxTodo);
  }

  async create(input: BlockInput): Promise<Block> {
    const block: NeoBlock = {
      id: this.source.newId(),
      title: input.title,
      start: new Date(input.start),
      end: new Date(input.end),
      kind: "flex",
      status: "planned",
      todoId: null,
      addonId: AI_ADDON_ID,
      groupId: null,
      externalId: null,
      externalCalendarId: null,
      colorValue: null,
      note: "",
      notifyOffsets: null,
    };
    if (input.todoId) {
      const todo = this.todos.get(input.todoId) ?? (await this.source.getTodo(input.todoId));
      // 受信箱にある ToDo のときだけ結びつける（ほかの予定に入っている ToDo を二重に入れない）
      if (todo && !todo.done && !todo.scheduledBlockId) {
        block.todoId = todo.id;
        this.todos.set(todo.id, { ...todo, scheduledBlockId: block.id });
      }
    }
    this.overlay.set(block.id, block);
    const after = toAiBlock(block);
    this.ops.push({ kind: "create", blockId: block.id, before: null, after });
    return after;
  }

  async update(before: Block, patch: BlockPatch): Promise<Block> {
    const raw = await this.raw(before.id);
    if (!raw) throw Object.assign(new Error(`予定が見つかりません: ${before.id}`), { code: 404 });
    const next: NeoBlock = {
      ...raw,
      ...(patch.title !== undefined ? { title: patch.title } : {}),
      ...(patch.start ? { start: new Date(patch.start) } : {}),
      ...(patch.end ? { end: new Date(patch.end) } : {}),
    };
    this.overlay.set(raw.id, next);
    const after = toAiBlock(next);
    this.ops.push({ kind: "update", blockId: raw.id, before: toAiBlock(raw), after });
    return after;
  }

  async remove(before: Block): Promise<void> {
    const raw = await this.raw(before.id);
    if (!raw) return;
    this.overlay.set(raw.id, null);
    // ToDo から入れた予定を消したら、その ToDo は受信箱に戻す（なくさないように）
    if (raw.todoId) {
      const todo = this.todos.get(raw.todoId) ?? (await this.source.getTodo(raw.todoId));
      if (todo && todo.scheduledBlockId === raw.id) this.todos.set(todo.id, { ...todo, scheduledBlockId: null });
    }
    this.ops.push({ kind: "delete", blockId: raw.id, before: toAiBlock(raw), after: null });
  }

  /** アプリに返す変更の差分 */
  changes(): ChangeSetJson {
    const upsertBlocks: Record<string, unknown>[] = [];
    const deleteBlockIds: string[] = [];
    for (const [id, b] of this.overlay) {
      if (b === null) deleteBlockIds.push(id);
      else upsertBlocks.push(blockJson(b));
    }
    return { upsertBlocks, deleteBlockIds, upsertTodos: [...this.todos.values()].map(todoJson) };
  }

  /** 結果カードの項目。作成・変更は変更後、削除は削除前 */
  items(): ChangeItem[] {
    const last = new Map<string, ChangeItem>();
    for (const o of this.ops) {
      const b = o.kind === "delete" ? o.before : o.after;
      if (!b) continue;
      const prev = last.get(o.blockId);
      // 同じ依頼の中で作ってから動かしたものは「追加」のまま
      const kind = prev?.kind === "create" && o.kind === "update" ? "create" : o.kind;
      if (prev?.kind === "create" && o.kind === "delete") {
        last.delete(o.blockId);
        continue;
      }
      last.set(o.blockId, { id: b.id, kind, title: b.title, start: b.start, end: b.end });
    }
    return [...last.values()].sort((a, b) => a.start.localeCompare(b.start));
  }

  private async raw(id: string): Promise<NeoBlock | null> {
    if (this.overlay.has(id)) return this.overlay.get(id) ?? null;
    return this.source.getBlock(id);
  }
}

function blockJson(b: NeoBlock): Record<string, unknown> {
  return {
    id: b.id,
    title: b.title,
    start: b.start.toISOString(),
    end: b.end.toISOString(),
    kind: b.kind,
    status: b.status,
    todoId: b.todoId ?? null,
    addonId: b.addonId ?? null,
    groupId: b.groupId ?? null,
    externalId: b.externalId ?? null,
    externalCalendarId: b.externalCalendarId ?? null,
    colorValue: b.colorValue ?? null,
    note: b.note ?? "",
    notifyOffsets: b.notifyOffsets ?? null,
  };
}

function todoJson(t: NeoTodo): Record<string, unknown> {
  return {
    id: t.id,
    title: t.title,
    estimateMin: t.estimateMin,
    due: t.due ? t.due.toISOString() : null,
    priority: t.priority,
    scheduledBlockId: t.scheduledBlockId ?? null,
    done: t.done,
    createdAt: t.createdAt ? t.createdAt.toISOString() : null,
  };
}

/** テスト用：メモリだけで動く source */
export class MemorySource implements CalendarSource {
  blocks = new Map<string, NeoBlock>();
  todoMap = new Map<string, NeoTodo>();
  private seq = 0;

  constructor(blocks: NeoBlock[] = [], todos: NeoTodo[] = []) {
    for (const b of blocks) this.blocks.set(b.id, b);
    for (const t of todos) this.todoMap.set(t.id, t);
  }

  async listBlocks(from: Date, to: Date) {
    return [...this.blocks.values()].filter((b) => b.end > from && b.start < to);
  }
  async getBlock(id: string) {
    return this.blocks.get(id) ?? null;
  }
  async listInboxTodos() {
    return [...this.todoMap.values()].filter((t) => !t.done && !t.scheduledBlockId);
  }
  async getTodo(id: string) {
    return this.todoMap.get(id) ?? null;
  }
  newId() {
    return `ai${++this.seq}`;
  }
}
