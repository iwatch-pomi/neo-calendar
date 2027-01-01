import type { ChatMessage } from "../types";
import type { AiSettings, PlanRecord, SavedBrief, Store, StoredChange } from "./types";

/** テスト用のメモリの保存先 */
export class MemoryStore implements Store {
  cost = new Map<string, number>();
  month = new Map<string, number>();
  total = new Map<string, number>();
  usage = new Map<string, number>();
  briefs = new Map<string, number>();
  locks = new Map<string, { token: string; until: number }>();
  rates = new Map<string, { start: number; count: number }>();
  messages = new Map<string, (ChatMessage & { changes?: StoredChange[] })[]>();
  plans = new Map<string, PlanRecord>();
  savedBriefs = new Map<string, SavedBrief>();
  billingLocks = new Map<string, { token: string; until: number }>();
  stripeCustomers = new Map<string, string>();
  testers = new Set<string>();
  settings = new Map<string, AiSettings>();

  async addCost(userId: string, date: string, usd: number) {
    const k = `${userId}/${date}`;
    const m = `${userId}/${date.slice(0, 7)}`;
    this.month.set(m, (this.month.get(m) ?? 0) + usd);
    this.total.set(date, (this.total.get(date) ?? 0) + usd);
    const v = (this.cost.get(k) ?? 0) + usd;
    this.cost.set(k, v);
    return v;
  }
  async getCost(userId: string, date: string) {
    return this.cost.get(`${userId}/${date}`) ?? 0;
  }
  async getMonthCost(userId: string, month: string) {
    return this.month.get(`${userId}/${month}`) ?? 0;
  }
  async getTotalCost(date: string) {
    return this.total.get(date) ?? 0;
  }
  async incrementUsage(userId: string, date: string) {
    const k = `${userId}/${date}`;
    const v = (this.usage.get(k) ?? 0) + 1;
    this.usage.set(k, v);
    return v;
  }
  async addBriefCount(userId: string, date: string, delta: number) {
    const k = `${userId}/${date}`;
    const v = (this.briefs.get(k) ?? 0) + delta;
    this.briefs.set(k, v);
    return v;
  }
  async getBriefCount(userId: string, date: string) {
    return this.briefs.get(`${userId}/${date}`) ?? 0;
  }
  async acquireAiLock(userId: string, token: string, ttlSeconds: number) {
    return this.acquire(this.locks, userId, token, ttlSeconds);
  }
  async acquireBillingLock(userId: string, token: string, ttlSeconds: number) {
    return this.acquire(this.billingLocks, userId, token, ttlSeconds);
  }
  async releaseBillingLock(userId: string, token: string) {
    if (this.billingLocks.get(userId)?.token === token) this.billingLocks.delete(userId);
  }
  private acquire(locks: Map<string, { token: string; until: number }>, userId: string, token: string, ttlSeconds: number) {
    const cur = locks.get(userId);
    if (cur && cur.until > Date.now()) return false;
    locks.set(userId, { token, until: Date.now() + ttlSeconds * 1000 });
    return true;
  }
  async getStripeCustomer(userId: string, livemode: boolean) {
    return this.stripeCustomers.get(`${userId}/${livemode}`) ?? null;
  }
  async setStripeCustomer(userId: string, customer: string, livemode: boolean) {
    this.stripeCustomers.set(`${userId}/${livemode}`, customer);
  }
  async isWebPurchaseTester(userId: string) {
    return this.testers.has(userId);
  }
  async releaseAiLock(userId: string, token: string) {
    if (this.locks.get(userId)?.token === token) this.locks.delete(userId);
  }
  async hitRateLimit(userId: string, key: string, windowSeconds: number) {
    const k = `${userId}/${key}`;
    const now = Date.now();
    const cur = this.rates.get(k);
    const next = cur && now - cur.start < windowSeconds * 1000 ? { start: cur.start, count: cur.count + 1 } : { start: now, count: 1 };
    this.rates.set(k, next);
    return next.count;
  }
  async addMessages(userId: string, messages: (ChatMessage & { changes?: StoredChange[] })[]) {
    this.messages.set(userId, [...(this.messages.get(userId) ?? []), ...messages]);
  }
  async recentMessages(userId: string, limit: number) {
    return (this.messages.get(userId) ?? []).slice(-limit).map(({ role, content }) => ({ role, content }));
  }
  async getPlan(userId: string) {
    return this.plans.get(userId) ?? null;
  }
  async setPlan(userId: string, record: PlanRecord) {
    this.plans.set(userId, record);
  }
  async saveBrief(userId: string, brief: SavedBrief) {
    this.savedBriefs.set(`${userId}/${brief.date}_${brief.tone}`, brief);
  }
  async getAiSettings(userId: string) {
    return this.settings.get(userId) ?? { instructions: null };
  }
  async deleteAccount(userId: string) {
    this.plans.delete(userId);
    for (const map of [this.cost, this.month, this.usage, this.briefs]) {
      for (const k of [...map.keys()]) if (k.startsWith(`${userId}/`)) map.delete(k);
    }
  }
}
