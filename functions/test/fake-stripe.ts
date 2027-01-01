import type Stripe from "stripe";

// テスト用の、小さな Stripe。本物と同じ形（必要なところだけ）で、契約・請求・返金をメモリに持つ。

const sec = (d: Date) => Math.floor(d.getTime() / 1000);
const missing = () => Object.assign(new Error("No such object"), { code: "resource_missing" });
const nextMonth = (d: Date) => {
  const n = new Date(d);
  n.setUTCMonth(n.getUTCMonth() + 1);
  return n;
};

type Sub = {
  id: string;
  customer: string;
  status: string;
  created: number;
  cancel_at_period_end: boolean;
  cancel_at: number | null;
  latest_invoice: string;
  metadata: Record<string, string>;
  items: { data: { id: string; price: Price; current_period_start: number; current_period_end: number }[] };
};
type Price = { id: string; lookup_key: string; currency: string; unit_amount: number; metadata: Record<string, string> };

export class FakeStripe {
  now: Date;
  seq = 0;
  customerMap = new Map<string, { id: string; deleted?: boolean; email?: string; metadata: Record<string, string> }>();
  subs = new Map<string, Sub>();
  sessionMap = new Map<string, { id: string; customer: string; status: string; url: string; params: Stripe.Checkout.SessionCreateParams }>();
  invoiceMap = new Map<string, { id: string; subscription: string; intent: string | null }>();
  refunded = new Set<string>();
  portals: Stripe.BillingPortal.SessionCreateParams[] = [];
  configs: { id: string; metadata: Record<string, string> }[] = [{ id: "bpc_1", metadata: { app: "labcale" } }];
  priceList: Price[] = [
    { id: "price_mini", lookup_key: "labcale_mini_monthly", currency: "jpy", unit_amount: 150, metadata: { plan: "mini" } },
    { id: "price_plus", lookup_key: "labcale_plus_monthly", currency: "jpy", unit_amount: 480, metadata: { plan: "plus" } },
  ];
  down = false;

  constructor(now: Date) {
    this.now = now;
  }

  private id(prefix: string) {
    if (this.down) throw new Error("Stripe に届きません");
    return `${prefix}_${++this.seq}`;
  }
  private check() {
    if (this.down) throw new Error("Stripe に届きません");
  }
  private sub(id: string) {
    const s = this.subs.get(id);
    if (!s) throw missing();
    return s;
  }
  private bill(s: Sub, paid: boolean) {
    const id = this.id("in");
    this.invoiceMap.set(id, { id, subscription: s.id, intent: paid ? this.id("pi") : null });
    s.latest_invoice = id;
  }

  // ---- 利用者・時間の動き ----

  /** 申し込みの画面で支払う。画面が無効なら払えない */
  pay(sessionUrl: string): { session: string; subscription: string } {
    const session = [...this.sessionMap.values()].find((s) => s.url === sessionUrl)!;
    if (session.status !== "open") throw new Error("この申し込みの画面は無効です");
    session.status = "complete";
    const price = this.priceList.find((p) => p.id === session.params.line_items![0]!.price)!;
    const s: Sub = {
      id: this.id("sub"),
      customer: session.customer,
      status: "active",
      created: sec(this.now),
      cancel_at_period_end: false,
      cancel_at: null,
      latest_invoice: "",
      metadata: session.params.subscription_data!.metadata as Record<string, string>,
      items: { data: [{ id: this.id("si"), price, current_period_start: sec(this.now), current_period_end: sec(nextMonth(this.now)) }] },
    };
    this.subs.set(s.id, s);
    this.bill(s, true);
    return { session: session.id, subscription: s.id };
  }
  /** 更新日が来る。支払いに失敗しても、本物と同じく期間は次の月に進む */
  renew(id: string, paid: boolean) {
    const s = this.sub(id);
    const item = s.items.data[0]!;
    this.now = new Date(item.current_period_end * 1000);
    if (s.cancel_at_period_end) {
      s.status = "canceled";
      return;
    }
    item.current_period_start = item.current_period_end;
    item.current_period_end = sec(nextMonth(this.now));
    s.status = paid ? "active" : "past_due";
    this.bill(s, paid);
  }
  payOverdue(id: string) {
    const s = this.sub(id);
    s.status = "active";
    this.invoiceMap.get(s.latest_invoice)!.intent = this.id("pi");
  }
  event(type: string, object: object, livemode = true): Stripe.Event {
    return { id: this.id("evt"), type, livemode, data: { object } } as unknown as Stripe.Event;
  }
  completed(r: { session: string; subscription: string }) {
    return this.event("checkout.session.completed", {
      id: r.session,
      customer: this.sessionMap.get(r.session)!.customer,
      subscription: r.subscription,
    });
  }
  charge(subId: string, invoice = this.sub(subId).latest_invoice, refunded = true) {
    return { id: "ch_1", customer: this.sub(subId).customer, payment_intent: this.invoiceMap.get(invoice)!.intent, refunded };
  }

  // ---- API ----

  customers = {
    create: async (p: { email?: string; metadata: Record<string, string> }) => {
      const c = { id: this.id("cus"), ...p };
      this.customerMap.set(c.id, c);
      return c;
    },
    retrieve: async (id: string) => {
      this.check();
      const c = this.customerMap.get(id);
      if (!c) throw missing();
      return c;
    },
    del: async (id: string) => {
      this.check();
      const c = this.customerMap.get(id);
      if (!c || c.deleted) throw missing();
      c.deleted = true;
      for (const s of this.subs.values()) if (s.customer === id) s.status = "canceled";
      for (const s of this.sessionMap.values()) if (s.customer === id) s.status = "expired";
    },
  };
  subscriptions = {
    list: async ({ customer }: { customer: string }) => {
      this.check();
      return { data: [...this.subs.values()].filter((s) => s.customer === customer && s.status !== "canceled") };
    },
    retrieve: async (id: string) => this.sub(id),
    cancel: async (id: string) => {
      const s = this.sub(id);
      if (s.status === "canceled") throw missing();
      s.status = "canceled";
      return s;
    },
  };
  prices = {
    list: async ({ lookup_keys }: { lookup_keys: string[] }) => ({ data: this.priceList.filter((p) => lookup_keys.includes(p.lookup_key)) }),
  };
  checkout = {
    sessions: {
      create: async (params: Stripe.Checkout.SessionCreateParams) => {
        const id = this.id("cs");
        const s = { id, customer: params.customer as string, status: "open", url: `https://checkout.stripe.com/${id}`, params };
        this.sessionMap.set(id, s);
        return s;
      },
      list: async ({ customer, status }: { customer: string; status: string }) => ({
        data: [...this.sessionMap.values()].filter((s) => s.customer === customer && s.status === status),
      }),
      expire: async (id: string) => {
        const s = this.sessionMap.get(id)!;
        if (s.status !== "open") throw new Error("無効にできません");
        s.status = "expired";
      },
    },
  };
  billingPortal = {
    configurations: { list: async () => ({ data: this.configs }) },
    sessions: {
      create: async (params: Stripe.BillingPortal.SessionCreateParams) => {
        this.portals.push(params);
        return { url: "https://billing.stripe.com/p/1" };
      },
    },
  };
  invoices = {
    retrieve: async (id: string) => ({ id, parent: { subscription_details: { subscription: this.invoiceMap.get(id)!.subscription } } }),
  };
  invoicePayments = {
    list: async (p: { invoice?: string; payment?: { payment_intent?: string } }) => ({
      data: [...this.invoiceMap.values()]
        .filter((i) => i.intent && (p.invoice ? i.id === p.invoice : i.intent === p.payment?.payment_intent))
        .map((i) => ({ invoice: i.id, payment: { payment_intent: i.intent } })),
    }),
  };
  refunds = {
    create: async ({ payment_intent }: { payment_intent: string }) => {
      if (this.refunded.has(payment_intent)) throw Object.assign(new Error(), { code: "charge_already_refunded" });
      this.refunded.add(payment_intent);
    },
  };
  charges = { retrieve: async () => this.charge([...this.subs.keys()][0]!) };

  get client() {
    return this as unknown as Stripe;
  }
}
