import { describe, expect, it } from "vitest";
import { AI_ADDON_ID, EXTERNAL_TITLE, RecordingCalendar, isAiEditable } from "../src/calendar";
import { at, block, source, todo } from "./helpers";

describe("AI が動かせる予定", () => {
  it("ずらせる予定だけ。ずらせない・Google から取り込んだ・完了した予定は動かさない", () => {
    expect(isAiEditable(block("a", "09:00", "10:00"))).toBe(true);
    expect(isAiEditable(block("b", "09:00", "10:00", { kind: "fixed" }))).toBe(false);
    expect(isAiEditable(block("c", "09:00", "10:00", { externalId: "g1" }))).toBe(false);
    expect(isAiEditable(block("d", "09:00", "10:00", { status: "done" }))).toBe(false);
  });
});

describe("Googleカレンダーの予定", () => {
  it("タイトルは AI に送らず、時間帯だけを見せる", async () => {
    const cal = new RecordingCalendar(source([block("g", "09:00", "10:00", { kind: "fixed", externalId: "ev1", title: "通院" })]));
    const [b] = await cal.list(at("00:00"), at("23:59"));
    expect(b.title).toBe(EXTERNAL_TITLE);
    expect(b.ai).toBe(false);
  });
});

describe("RecordingCalendar", () => {
  it("書き込みはメモリに重ね、ChangeSet として返す（source は変えない）", async () => {
    const src = source([block("a", "09:00", "10:00")]);
    const cal = new RecordingCalendar(src);
    const created = await cal.create({ title: "資料作成", start: at("13:00").toISOString(), end: at("14:00").toISOString() });
    const a = (await cal.get("a"))!;
    await cal.update(a, { start: at("10:00").toISOString(), end: at("11:00").toISOString() });

    const list = await cal.list(at("00:00"), at("23:59"));
    expect(list.map((b) => b.id)).toEqual(["a", created.id]);
    expect(list[0].start).toBe(at("10:00").toISOString());
    expect(src.blocks.get("a")!.start).toEqual(at("09:00"));

    const changes = cal.changes();
    expect(changes.deleteBlockIds).toEqual([]);
    const made = changes.upsertBlocks.find((b) => b.id === created.id)!;
    expect(made).toMatchObject({ title: "資料作成", kind: "flex", status: "planned", addonId: AI_ADDON_ID });
    expect(cal.items().map((i) => [i.kind, i.title])).toEqual([
      ["update", "a"],
      ["create", "資料作成"],
    ]);
  });

  it("受信箱の ToDo を予定に入れると、ToDo が予定に結びつく。消すと受信箱に戻る", async () => {
    const cal = new RecordingCalendar(source([], [todo("t1", { title: "請求書" })]));
    expect((await cal.inbox()).map((t) => t.id)).toEqual(["t1"]);
    const b = await cal.create({ title: "請求書", start: at("15:00").toISOString(), end: at("15:30").toISOString(), todoId: "t1" });
    expect(b.todoId).toBe("t1");
    expect(await cal.inbox()).toEqual([]);
    expect(cal.changes().upsertTodos).toMatchObject([{ id: "t1", scheduledBlockId: b.id }]);

    await cal.remove(b);
    expect((await cal.inbox()).map((t) => t.id)).toEqual(["t1"]);
    expect(cal.changes()).toMatchObject({ upsertBlocks: [], deleteBlockIds: [b.id], upsertTodos: [{ id: "t1", scheduledBlockId: null }] });
    // 作ってすぐ消したものは、結果カードに出さない
    expect(cal.items()).toEqual([]);
  });

  it("ほかの予定に入っている ToDo は二重に結びつけない", async () => {
    const cal = new RecordingCalendar(source([], [todo("t1", { scheduledBlockId: "x" })]));
    const b = await cal.create({ title: "x", start: at("15:00").toISOString(), end: at("15:30").toISOString(), todoId: "t1" });
    expect(b.todoId).toBeUndefined();
    expect(cal.changes().upsertTodos).toEqual([]);
  });
});
