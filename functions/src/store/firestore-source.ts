import { Timestamp, type DocumentData, type Firestore } from "firebase-admin/firestore";
import type { CalendarSource, NeoBlock, NeoTodo } from "../calendar";

// AI が読む予定と ToDo（users/{uid}/blocks・todos）。アプリと同じ形で保存されている（日時は Timestamp）。
// AI はここに書き込まない（変更は ChangeSet としてアプリに返し、アプリが反映する）

/** 1つの予定の最大の長さ。範囲の検索の下限を広げるのに使う（アプリと同じ） */
const MAX_BLOCK_MS = 2 * 24 * 60 * 60 * 1000;

const toDate = (v: unknown): Date | null => (v instanceof Timestamp ? v.toDate() : v instanceof Date ? v : null);
const str = (v: unknown): string | null => (typeof v === "string" ? v : null);

export function blockFromDoc(id: string, d: DocumentData): NeoBlock | null {
  const start = toDate(d.start);
  const end = toDate(d.end);
  if (!start || !end) return null;
  return {
    id,
    title: str(d.title) ?? "",
    start,
    end,
    kind: d.kind === "fixed" ? "fixed" : "flex",
    status: d.status === "done" || d.status === "doing" ? d.status : "planned",
    todoId: str(d.todoId),
    addonId: str(d.addonId),
    groupId: str(d.groupId),
    externalId: str(d.externalId),
    externalCalendarId: str(d.externalCalendarId),
    colorValue: typeof d.colorValue === "number" ? d.colorValue : null,
    note: str(d.note) ?? "",
    notifyOffsets: Array.isArray(d.notifyOffsets)
      ? d.notifyOffsets.filter((o: unknown): o is number => typeof o === "number")
      : null,
  };
}

export function todoFromDoc(id: string, d: DocumentData): NeoTodo {
  return {
    id,
    title: str(d.title) ?? "",
    estimateMin: typeof d.estimateMin === "number" ? d.estimateMin : 30,
    due: toDate(d.due),
    priority: typeof d.priority === "number" ? d.priority : 1,
    scheduledBlockId: str(d.scheduledBlockId),
    done: d.done === true,
    createdAt: toDate(d.createdAt),
  };
}

export class FirestoreCalendarSource implements CalendarSource {
  constructor(
    private db: Firestore,
    private uid: string,
  ) {}

  private get user() {
    return this.db.collection("users").doc(this.uid);
  }

  async listBlocks(from: Date, to: Date): Promise<NeoBlock[]> {
    const snap = await this.user
      .collection("blocks")
      .where("start", ">=", Timestamp.fromMillis(from.getTime() - MAX_BLOCK_MS))
      .where("start", "<", Timestamp.fromDate(to))
      .get();
    return snap.docs
      .map((d) => blockFromDoc(d.id, d.data()))
      .filter((b): b is NeoBlock => b !== null && b.end > from && b.start < to);
  }

  async getBlock(id: string): Promise<NeoBlock | null> {
    const snap = await this.user.collection("blocks").doc(id).get();
    return snap.exists ? blockFromDoc(snap.id, snap.data()!) : null;
  }

  async listInboxTodos(): Promise<NeoTodo[]> {
    const snap = await this.user.collection("todos").where("done", "==", false).get();
    return snap.docs.map((d) => todoFromDoc(d.id, d.data())).filter((t) => !t.scheduledBlockId);
  }

  async getTodo(id: string): Promise<NeoTodo | null> {
    const snap = await this.user.collection("todos").doc(id).get();
    return snap.exists ? todoFromDoc(snap.id, snap.data()!) : null;
  }

  newId(): string {
    // アプリと同じく、Firestore の自動 ID を使う
    return this.user.collection("blocks").doc().id;
  }
}
