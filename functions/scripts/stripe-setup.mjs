// Stripe に、ラボカレの有料プランの商品・価格・契約の管理の画面・webhook を作る。
// 何度動かしても、同じものは二重に作らない。テスト用の鍵で1回、本番用の鍵で1回動かす。
//
//   npm --prefix functions run build
//   node functions/scripts/stripe-setup.mjs
//
// 鍵（sk_test_… / sk_live_…）は、動かすと聞かれるので貼り付ける（画面にもファイルにも残さない）。
import { createInterface } from "node:readline";
import { Writable } from "node:stream";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const Stripe = require("stripe");
const { PLANS, PAID_PLANS } = require("../lib/plans.js");
const { PRICE_KEYS } = require("../lib/stripe-config.js");
const { WEBHOOK_EVENTS } = require("../lib/web-billing.js");

const SITE = "https://about.labcale.com";
const WEBHOOK_URL = "https://asia-northeast1-neocalendar-b00ab.cloudfunctions.net/stripeWebhook";

async function askKey() {
  if (process.env.STRIPE_SECRET_KEY) return process.env.STRIPE_SECRET_KEY.trim();
  process.stdout.write("Stripe のシークレットキーを貼り付けて Enter（画面には出ません）：");
  const muted = new Writable({ write: (_c, _e, cb) => cb() });
  const rl = createInterface({ input: process.stdin, output: muted, terminal: true });
  const key = await new Promise((resolve) => rl.question("", resolve));
  rl.close();
  console.log();
  return key.trim();
}

const key = await askKey();
if (!/^(sk|rk)_(test|live)_/.test(key)) {
  console.error("シークレットキー（sk_test_… か sk_live_…）ではないようです。公開キー（pk_…）は使えません。");
  process.exit(1);
}
const live = /^(sk|rk)_live_/.test(key);
// STRIPE_MOCK_PORT は、試験用のサーバー（stripe-mock）で確かめるときだけ使う
const mock = process.env.STRIPE_MOCK_PORT;
const stripe = new Stripe(key, mock ? { host: "localhost", port: Number(mock), protocol: "http" } : {});
console.log(live ? "【本番】の Stripe に作ります" : "【テスト】の Stripe に作ります");

// 1. 商品と価格
const products = [];
for (const plan of PAID_PLANS) {
  const rule = PLANS[plan];
  let price = (await stripe.prices.list({ lookup_keys: [PRICE_KEYS[plan]], active: true, limit: 1 })).data[0];
  if (price && price.unit_amount !== rule.priceYen && !mock) {
    console.error(`${rule.label}の価格が ¥${price.unit_amount} で登録されています（アプリは ¥${rule.priceYen}）。直してからやり直してください。`);
    process.exit(1);
  }
  if (!price) {
    price = await stripe.prices.create({
      currency: "jpy",
      unit_amount: rule.priceYen,
      recurring: { interval: "month" },
      lookup_key: PRICE_KEYS[plan],
      metadata: { plan },
      product_data: { name: `ラボカレ ${rule.label}プラン`, metadata: { plan } },
    });
    console.log(`作りました：${rule.label}（¥${rule.priceYen}/月）`);
  } else {
    console.log(`あります：${rule.label}（¥${price.unit_amount}/月）`);
  }
  products.push({ product: typeof price.product === "string" ? price.product : price.product.id, prices: [price.id] });
}

// 2. 契約の管理の画面（解約は期間の終わりに、上のプランへはすぐに差額だけ、下のプランへは次の更新日に）
const portal = {
  business_profile: { privacy_policy_url: `${SITE}/privacy.html`, terms_of_service_url: `${SITE}/terms.html` },
  features: {
    customer_update: { enabled: true, allowed_updates: ["email"] },
    invoice_history: { enabled: true },
    payment_method_update: { enabled: true },
    subscription_cancel: { enabled: true, mode: "at_period_end" },
    subscription_update: {
      enabled: true,
      default_allowed_updates: ["price"],
      products,
      proration_behavior: "always_invoice",
      schedule_at_period_end: { conditions: [{ type: "decreasing_item_amount" }] },
    },
  },
  metadata: { app: "labcale" },
};
const saved = (await stripe.billingPortal.configurations.list({ active: true, limit: 100 })).data.find((c) => c.metadata?.app === "labcale");
if (saved) await stripe.billingPortal.configurations.update(saved.id, portal);
else await stripe.billingPortal.configurations.create(portal);
console.log(saved ? "更新しました：契約の管理の画面" : "作りました：契約の管理の画面");

// 3. webhook
const hook = (await stripe.webhookEndpoints.list({ limit: 100 })).data.find((h) => h.url === WEBHOOK_URL);
if (hook) {
  await stripe.webhookEndpoints.update(hook.id, { enabled_events: [...WEBHOOK_EVENTS] });
  console.log("あります：webhook（署名シークレットは、Stripe の画面の「Webhook」から見られます）");
} else {
  const made = await stripe.webhookEndpoints.create({
    url: WEBHOOK_URL,
    enabled_events: [...WEBHOOK_EVENTS],
    ...(mock ? {} : { api_version: Stripe.API_VERSION }),
  });
  console.log("作りました：webhook\n");
  console.log("次のコマンドを実行して、下の値を貼り付けてください（チャットやメモには残さないでください）：");
  console.log("  firebase functions:secrets:set STRIPE_WEBHOOK_SECRET");
  console.log(`  ${made.secret}`);
}
