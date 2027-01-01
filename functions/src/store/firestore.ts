import { FieldValue, Timestamp, type Firestore } from "firebase-admin/firestore";
import { normalizeInstructions } from "../custom-instructions";
import { toPlan } from "../plans";
import type { ChatMessage } from "../types";
import type { AiSettings, PlanRecord, SavedBrief, Store, StoredChange } from "./types";

// Firestore の保存先。
// - aiAccounts/{uid}            プランと契約（App Store・Web から読んだもの）、Stripe の顧客 ID、AI の依頼の鍵。サーバーだけが書く（firestore.rules で本人は読むだけ）
// - aiAccounts/{uid}/days/{日付}   その日の AI の費用・回数・「AIで更新」の回数
// - aiAccounts/{uid}/months/{月}   その月の AI の費用
// - aiAccounts/{uid}/rates/{種類}  短い時間に送れる回数を数える
// - aiGlobal/{日付}               全員の AI の費用の合計（異常な費用を止める最後の安全装置）
// - users/{uid}/aiMessages        チャット履歴（本人のデータ。アプリも読み書きする）
// - users/{uid}/aiBriefs          AIブリーフ（本人のデータ）
// - users/{uid}/addonSettings/ai_assistant  AI の設定（本人が書く）

/** AI に渡す、過去の発言1件の長さの上限（依頼は1000文字まで。AI の返事が長いときの余裕を見る） */
const MAX_HISTORY_CHARS = 4000;

export class FirestoreStore implements Store {
  constructor(private db: Firestore) {}

  private account(uid: string) {
    return this.db.collection("aiAccounts").doc(uid);
  }
  private day(uid: string, date: string) {
    return this.account(uid).collection("days").doc(date);
  }
  private month(uid: string, month: string) {
    return this.account(uid).collection("months").doc(month);
  }

  async addCost(userId: string, date: string, usd: number): Promise<number> {
    const day = this.day(userId, date);
    const month = this.month(userId, date.slice(0, 7));
    const total = this.db.collection("aiGlobal").doc(date);
    return this.db.runTransaction(async (tx) => {
      const snap = await tx.get(day);
      const next = ((snap.get("usd") as number | undefined) ?? 0) + usd;
      tx.set(day, { usd: next }, { merge: true });
      tx.set(month, { usd: FieldValue.increment(usd) }, { merge: true });
      tx.set(total, { usd: FieldValue.increment(usd) }, { merge: true });
      return next;
    });
  }

  async getCost(userId: string, date: string): Promise<number> {
    return ((await this.day(userId, date).get()).get("usd") as number | undefined) ?? 0;
  }

  async getMonthCost(userId: string, month: string): Promise<number> {
    return ((await this.month(userId, month).get()).get("usd") as number | undefined) ?? 0;
  }

  async getTotalCost(date: string): Promise<number> {
    return ((await this.db.collection("aiGlobal").doc(date).get()).get("usd") as number | undefined) ?? 0;
  }

  async incrementUsage(userId: string, date: string): Promise<number> {
    return this.incrementField(this.day(userId, date), "count", 1);
  }

  async addBriefCount(userId: string, date: string, delta: number): Promise<number> {
    return this.incrementField(this.day(userId, date), "briefs", delta);
  }

  async getBriefCount(userId: string, date: string): Promise<number> {
    return ((await this.day(userId, date).get()).get("briefs") as number | undefined) ?? 0;
  }

  async acquireAiLock(userId: string, token: string, ttlSeconds: number): Promise<boolean> {
    return this.acquire("lock", userId, token, ttlSeconds);
  }

  async releaseAiLock(userId: string, token: string): Promise<void> {
    return this.release("lock", userId, token);
  }

  async acquireBillingLock(userId: string, token: string, ttlSeconds: number): Promise<boolean> {
    return this.acquire("billingLock", userId, token, ttlSeconds);
  }

  async releaseBillingLock(userId: string, token: string): Promise<void> {
    return this.release("billingLock", userId, token);
  }

  private async acquire(field: string, userId: string, token: string, ttlSeconds: number): Promise<boolean> {
    const ref = this.account(userId);
    return this.db.runTransaction(async (tx) => {
      const lock = (await tx.get(ref)).get(field) as { token: string; until: number } | undefined;
      if (lock && lock.until > Date.now()) return false;
      tx.set(ref, { [field]: { token, until: Date.now() + ttlSeconds * 1000 } }, { merge: true });
      return true;
    });
  }

  private async release(field: string, userId: string, token: string): Promise<void> {
    const ref = this.account(userId);
    await this.db.runTransaction(async (tx) => {
      const lock = (await tx.get(ref)).get(field) as { token: string } | undefined;
      if (lock?.token === token) tx.update(ref, { [field]: FieldValue.delete() });
    });
  }

  async hitRateLimit(userId: string, key: string, windowSeconds: number): Promise<number> {
    const ref = this.account(userId).collection("rates").doc(key);
    return this.db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const now = Date.now();
      const start = (snap.get("start") as number | undefined) ?? 0;
      const count = (snap.get("count") as number | undefined) ?? 0;
      const next = now - start < windowSeconds * 1000 ? { start, count: count + 1 } : { start: now, count: 1 };
      tx.set(ref, next);
      return next.count;
    });
  }

  async addMessages(userId: string, messages: (ChatMessage & { changes?: StoredChange[] })[]): Promise<void> {
    const col = this.db.collection("users").doc(userId).collection("aiMessages");
    const batch = this.db.batch();
    const now = Date.now();
    // 同じ時刻だと順番が決まらないので、1ミリ秒ずつずらす
    messages.forEach((m, i) => {
      batch.set(col.doc(), {
        role: m.role,
        content: m.content,
        ...(m.changes?.length ? { changes: m.changes } : {}),
        createdAt: Timestamp.fromMillis(now + i),
      });
    });
    await batch.commit();
  }

  async recentMessages(userId: string, limit: number): Promise<ChatMessage[]> {
    const snap = await this.db
      .collection("users")
      .doc(userId)
      .collection("aiMessages")
      .orderBy("createdAt", "desc")
      .limit(limit)
      .get();
    return snap.docs
      .map((d) => ({ role: d.get("role"), content: d.get("content") }))
      // 履歴は本人が書き換えられるので、空のもの（AI がエラーになる）は除き、長すぎるもの（費用が増える）は切る
      .filter((m): m is ChatMessage => (m.role === "user" || m.role === "assistant") && typeof m.content === "string" && m.content.trim() !== "")
      .map((m) => ({ role: m.role, content: m.content.slice(0, MAX_HISTORY_CHARS) }))
      .reverse();
  }

  async getPlan(userId: string): Promise<PlanRecord | null> {
    const snap = await this.account(userId).get();
    if (!snap.exists || !snap.get("checkedAt")) return null;
    return {
      plan: toPlan(snap.get("plan")),
      expiresAt: (snap.get("expiresAt") as string | null | undefined) ?? null,
      checkedAt: snap.get("checkedAt") as string,
      subscriptions: (snap.get("subscriptions") as PlanRecord["subscriptions"] | undefined) ?? null,
    };
  }

  async getStripeCustomer(userId: string, livemode: boolean): Promise<string | null> {
    const ids = (await this.account(userId).get()).get("stripeCustomers") as Record<string, string> | undefined;
    return ids?.[livemode ? "live" : "test"] ?? null;
  }

  async setStripeCustomer(userId: string, customer: string, livemode: boolean): Promise<void> {
    await this.account(userId).set({ stripeCustomers: { [livemode ? "live" : "test"]: customer } }, { merge: true });
  }

  async isWebPurchaseTester(userId: string): Promise<boolean> {
    return (await this.account(userId).get()).get("webPurchaseTester") === true;
  }

  async setPlan(userId: string, record: PlanRecord): Promise<void> {
    await this.account(userId).set(record, { merge: true });
  }

  async saveBrief(userId: string, brief: SavedBrief): Promise<void> {
    await this.db.collection("users").doc(userId).collection("aiBriefs").doc(`${brief.date}_${brief.tone}`).set(brief);
  }

  async getAiSettings(userId: string): Promise<AiSettings> {
    const snap = await this.db.collection("users").doc(userId).collection("addonSettings").doc("ai_assistant").get();
    const config = (snap.get("config") ?? {}) as Record<string, unknown>;
    return { instructions: normalizeInstructions(typeof config.instructions === "string" ? config.instructions : null) };
  }

  async deleteAccount(userId: string): Promise<void> {
    await this.db.recursiveDelete(this.account(userId));
  }

  private async incrementField(ref: FirebaseFirestore.DocumentReference, field: string, delta: number): Promise<number> {
    return this.db.runTransaction(async (tx) => {
      const next = ((await tx.get(ref)).get(field) as number | undefined ?? 0) + delta;
      tx.set(ref, { [field]: next }, { merge: true });
      return next;
    });
  }
}
