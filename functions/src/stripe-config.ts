// Web 版の有料プラン（Stripe）の設定。
//
// STRIPE_ENABLED が false のあいだは、Web での購入に関わるものを何も動かさない（鍵も要らない）。
// Stripe の準備（docs/web-billing-setup.md）が済んだら true にしてデプロイする。
// テスト用の鍵（sk_test_…）のあいだは、aiAccounts/{uid} の webPurchaseTester が true の人だけが購入できる。
export const STRIPE_ENABLED: boolean = false;

/** 購入のあとに戻ってよい Web 版の URL（ほかのサイトへは戻さない） */
export const WEB_ORIGINS = ["https://app.labcale.com", "https://labcale.web.app"];

/** 更新の支払いに失敗しても、使い続けられる日数（そのあいだに Stripe が引き落としをやり直す） */
export const PAYMENT_GRACE_DAYS = 7;

/** 申し込みの画面を開いておける時間（分）。Stripe の決まりで30分以上 */
export const CHECKOUT_MINUTES = 31;

/** Stripe の価格の「検索キー」（scripts/stripe-setup.mjs が作る） */
export const PRICE_KEYS = { mini: "labcale_mini_monthly", plus: "labcale_plus_monthly" } as const;
