import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import * as functionsV1 from "firebase-functions/v1";
import { defineSecret } from "firebase-functions/params";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { HttpsError, onCall, onRequest, type CallableRequest, type FunctionsErrorCode } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import Stripe from "stripe";
import { currentPlan, deleteSubscriber, refreshPlan, userIdsFromEvent, verifyWebhookAuth, type PlanOptions } from "./billing";
import { cleanupUser } from "./cleanup";
import { rateLimit } from "./guards";
import { describeError, handleBrief, handleChat, handleQuote, handleStatus, type Deps } from "./handlers";
import { FirestoreStore } from "./store/firestore";
import { FirestoreCalendarSource } from "./store/firestore-source";
import { STRIPE_ENABLED } from "./stripe-config";
import {
  createCheckout,
  createPortal,
  deleteStripeCustomer,
  handleStripeEvent,
  isLiveKey,
  readStripeSubscriptions,
  webPurchaseAllowed,
  type WebBillingDeps,
} from "./web-billing";
import { WebPush, WebPushError, affectsPush, vapidKeys, webPushSender, type VapidKeys } from "./web-push";

// ラボカレの AIアシスタント（有料アドオン）のサーバー。
// アプリは Firebase の callable（ログインしたユーザーだけ）で呼ぶ。鍵（Anthropic・RevenueCat・Stripe）はここにだけ置く。
// 鍵は Secret Manager に入れる：firebase functions:secrets:set ANTHROPIC_API_KEY など（docs/ai-addon-setup.md）

initializeApp();
const db = getFirestore();
const store = new FirestoreStore(db);

const ANTHROPIC_API_KEY = defineSecret("ANTHROPIC_API_KEY");
/** RevenueCat の「シークレット API キー」（REST API v1 でプランを読む） */
const REVENUECAT_SECRET_KEY = defineSecret("REVENUECAT_SECRET_KEY");
/** RevenueCat の webhook の Authorization ヘッダーに入れる値（管理画面で同じ値を設定する） */
const REVENUECAT_WEBHOOK_AUTH = defineSecret("REVENUECAT_WEBHOOK_AUTH");
// Web（Stripe）の鍵。使わないあいだは定義しない（定義するだけで、デプロイのときに値を聞かれるため）
const STRIPE_SECRET_KEY = STRIPE_ENABLED ? defineSecret("STRIPE_SECRET_KEY") : null;
const STRIPE_WEBHOOK_SECRET = STRIPE_ENABLED ? defineSecret("STRIPE_WEBHOOK_SECRET") : null;

/** プランを決めるのに使う鍵 */
const planSecrets = [REVENUECAT_SECRET_KEY, ...(STRIPE_SECRET_KEY ? [STRIPE_SECRET_KEY] : [])];

let stripeClient: Stripe | null = null;
/** Web（Stripe）の入口。使わないあいだは null */
function webBilling(): WebBillingDeps | null {
  const key = STRIPE_SECRET_KEY?.value().trim();
  if (!key) return null;
  stripeClient ??= new Stripe(key, { maxNetworkRetries: 2, timeout: 20_000 });
  return { store, stripe: stripeClient, livemode: isLiveKey(key), refresh: (uid) => refreshPlan(store, uid, planOptions()) };
}

function planOptions(): PlanOptions {
  const web = webBilling();
  return {
    apiKey: REVENUECAT_SECRET_KEY.value(),
    ...(web ? { webSubscriptions: (uid: string) => readStripeSubscriptions(web, uid) } : {}),
  };
}

/** そのユーザー（Firebase のアカウント）がいるか */
async function userExists(uid: string): Promise<boolean> {
  try {
    await getAuth().getUser(uid);
    return true;
  } catch (err) {
    const code = (err as { code?: string }).code;
    if (code === "auth/user-not-found" || code === "auth/invalid-uid") return false;
    throw err;
  }
}


const REGION = "asia-northeast1";
const callOptions = {
  region: REGION,
  // budget.ts の AI_TIME_LIMIT_MS（100秒）より長くする
  timeoutSeconds: 120,
  memory: "512MiB" as const,
  secrets: [ANTHROPIC_API_KEY, ...planSecrets],
  // 同時に動かす数の上限（費用の暴走を防ぐ）
  maxInstances: 20,
};

function depsFor(req: CallableRequest): Deps {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "ログインしてください");
  const web = webBilling();
  return {
    store,
    userId: uid,
    source: new FirestoreCalendarSource(db, uid),
    plan: () => currentPlan(store, uid, planOptions()),
    ...(web ? { webPurchase: () => webPurchaseAllowed(web, uid) } : {}),
  };
}

/** 中のエラーを、アプリに見せるエラーにする（思わぬエラーの中身は見せない） */
async function run<T>(fn: () => Promise<T>, failed = "AIの処理中にエラーが発生しました。時間をおいてもう一度お試しください"): Promise<T> {
  try {
    return await fn();
  } catch (err) {
    if (err instanceof HttpsError) throw err;
    const known = describeError(err);
    if (known) throw new HttpsError(known.code as FunctionsErrorCode, known.message, known.details);
    console.error(err);
    throw new HttpsError("internal", failed);
  }
}

/** AIチャット：予定を作る・動かす。変更はアプリに返し、アプリが反映する（［元に戻す］できる） */
export const aiChat = onCall(callOptions, (req) => run(() => handleChat(depsFor(req), req.data)));

/** AIで更新：その日の「AIのおすすめ」を作る */
export const aiBrief = onCall(callOptions, (req) => run(() => handleBrief(depsFor(req), req.data)));

/** ストイックのひと言 */
export const aiQuote = onCall(callOptions, (req) => run(() => handleQuote(depsFor(req), req.data)));

/** 今のプランと AI の残り（AI は使わない） */
export const aiStatus = onCall({ ...callOptions, timeoutSeconds: 30, memory: "256MiB" }, (req) =>
  run(() => handleStatus(depsFor(req))),
);

/** 購入・復元の直後に、RevenueCat からプランを読み直す */
export const aiRefreshPlan = onCall({ ...callOptions, timeoutSeconds: 30, memory: "256MiB" }, (req) =>
  run(async () => {
    const deps = depsFor(req);
    await rateLimit(store, deps.userId, "billing");
    await refreshPlan(store, deps.userId, planOptions());
    return handleStatus(deps);
  }),
);

const webCallOptions = { region: REGION, secrets: planSecrets, timeoutSeconds: 60, memory: "256MiB" as const, maxInstances: 10 };

async function web<T>(req: CallableRequest, fn: (deps: WebBillingDeps, user: { uid: string; email?: string }) => Promise<T>): Promise<T> {
  return run(async () => {
    const uid = req.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "ログインしてください");
    const deps = webBilling();
    if (!deps) throw new HttpsError("failed-precondition", "Web での申し込みは準備中です");
    await rateLimit(store, uid, "billing");
    return fn(deps, { uid, email: req.auth?.token.email });
  }, "お支払いの画面を開けませんでした。時間をおいてもう一度お試しください");
}

/** Web 版：有料プランの申し込み（または変更）の、Stripe の画面の URL を作る */
export const webCheckout = STRIPE_ENABLED ? onCall(webCallOptions, (req) => web(req, (d, user) => createCheckout(d, user, req.data))) : undefined;

/** Web 版：契約の管理（解約・カードの変更・領収書）の、Stripe の画面の URL を作る */
export const webPortal = STRIPE_ENABLED ? onCall(webCallOptions, (req) => web(req, (d, user) => createPortal(d, user.uid, req.data))) : undefined;

/** Stripe の webhook（申し込み・更新・支払いの失敗・解約・返金）。署名を確かめ、プランを読み直す */
export const stripeWebhook = STRIPE_WEBHOOK_SECRET
  ? onRequest(
      { region: REGION, secrets: [...planSecrets, STRIPE_WEBHOOK_SECRET], timeoutSeconds: 60, memory: "256MiB", maxInstances: 5 },
      async (req, res) => {
        if (req.method !== "POST") {
          res.status(405).send("Method Not Allowed");
          return;
        }
        const deps = webBilling();
        if (!deps) {
          res.status(503).send("not configured");
          return;
        }
        let event: Stripe.Event;
        try {
          event = deps.stripe.webhooks.constructEvent(req.rawBody, req.get("stripe-signature") ?? "", STRIPE_WEBHOOK_SECRET.value().trim());
        } catch {
          res.status(400).send("bad signature");
          return;
        }
        try {
          await handleStripeEvent({ ...deps, userExists }, event);
          res.status(200).send("ok");
        } catch (err) {
          console.error("Stripe の知らせを処理できませんでした", event.type, err);
          // Stripe がやり直す
          res.status(500).send("retry");
        }
      },
    )
  : undefined;

/** RevenueCat の webhook（購入・更新・解約・返金など）。届いたら、そのユーザーのプランを読み直す */
export const revenuecatWebhook = onRequest(
  { region: REGION, secrets: [...planSecrets, REVENUECAT_WEBHOOK_AUTH], timeoutSeconds: 30, memory: "256MiB", maxInstances: 5 },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).send("Method Not Allowed");
      return;
    }
    if (!verifyWebhookAuth(req.get("authorization"), REVENUECAT_WEBHOOK_AUTH.value())) {
      res.status(401).send("Unauthorized");
      return;
    }
    try {
      for (const uid of userIdsFromEvent(req.body)) {
        // 消したアカウントのお知らせ（解約前の更新・期限切れなど）で、データを作り直さない
        if (!(await userExists(uid))) continue;
        await refreshPlan(store, uid, planOptions());
      }
      res.status(200).send("ok");
    } catch (err) {
      console.error("webhook でプランを読み直せませんでした", err);
      // RevenueCat がやり直す
      res.status(500).send("retry");
    }
  },
);

let vapid: VapidKeys | null = null;
const getVapid = async () => (vapid ??= await vapidKeys(db));
const webPushService = new WebPush(db, webPushSender(getVapid, "https://app.labcale.com"));

/**
 * Web 版の予定の通知：この端末の登録など。
 * - key        … 通知を使えるか確かめ、登録に使う公開鍵を返す
 * - register   … この端末と通知の設定を登録する
 * - unregister … この端末に送るのをやめる
 * - test       … この端末に、テストの通知を送る
 */
export const webPush = onCall({ region: REGION, timeoutSeconds: 30, memory: "256MiB", maxInstances: 10 }, (req) =>
  run(async () => {
    const uid = req.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "ログインしてください");
    await rateLimit(store, uid, "push");
    try {
      switch (req.data?.action) {
        case "key":
          await webPushService.requireAllowed(uid);
          return { publicKey: (await getVapid()).publicKey };
        case "register":
          await webPushService.register(uid, req.data);
          return { ok: true };
        case "unregister":
          await webPushService.unregister(uid, req.data.endpoint);
          return { ok: true };
        case "test":
          await webPushService.sendTest(uid, req.data.endpoint);
          return { ok: true };
        default:
          throw new HttpsError("invalid-argument", "操作がわかりません");
      }
    } catch (err) {
      if (err instanceof WebPushError) throw new HttpsError(err.code, err.message);
      throw err;
    }
  }, "通知の設定を変えられませんでした。時間をおいてもう一度お試しください"),
);

/** 1分ごとに、時刻が来た予定の通知を送る */
export const webPushSend = onSchedule(
  { schedule: "* * * * *", region: REGION, timeoutSeconds: 120, memory: "256MiB", maxInstances: 1, retryCount: 0 },
  async () => {
    await webPushService.sendDue();
  },
);

/** 予定が変わったら、その予定の通知の時刻を直す */
export const webPushPlan = onDocumentWritten(
  { document: "users/{uid}/blocks/{blockId}", region: REGION, timeoutSeconds: 60, memory: "256MiB", maxInstances: 10 },
  async (event) => {
    const after = event.data?.after.data();
    if (!affectsPush(event.data?.before.data(), after)) return;
    await webPushService.onBlockWrite(event.params.uid, event.params.blockId, after, Date.parse(event.time));
  },
);

/**
 * アカウントを消したら、その人のデータをサーバーに残さない。
 * アプリも消すが、途中で通信が切れたときや、これから増えるデータの消し忘れに備えて、
 * users/{uid} の下をすべて・AI のデータ（使用量・プラン）・送ったアドオンの要望を消す。
 */
export const aiCleanupOnDelete = functionsV1
  .region(REGION)
  // 予定がとても多い人でも、途中で打ち切られないように長めにする
  .runWith({ timeoutSeconds: 300, secrets: planSecrets })
  .auth.user()
  .onDelete(async (user) => {
    const uid = user.uid;
    await cleanupUser([
      { name: "revenuecat", run: () => deleteSubscriber(uid, { apiKey: REVENUECAT_SECRET_KEY.value() }) },
      {
        // Web の契約を終わらせてから、顧客 ID の入ったデータを消す（先に消すと、請求を止められなくなる）
        name: "stripe・aiAccounts",
        run: async () => {
          const web = webBilling();
          const customer = web && (await store.getStripeCustomer(uid, web.livemode));
          if (web && customer) await deleteStripeCustomer(web.stripe, customer);
          await store.deleteAccount(uid);
        },
      },
      { name: "pushDevices", run: () => webPushService.deleteUser(uid) },
      { name: "users", run: () => db.recursiveDelete(db.collection("users").doc(uid)) },
      {
        // アドオンの要望（addonRequests）は本人が消せないので、ここで消す
        name: "addonRequests",
        run: async () => {
          const requests = await db.collection("addonRequests").where("uid", "==", uid).get();
          const writer = db.bulkWriter();
          for (const d of requests.docs) void writer.delete(d.ref);
          await writer.close();
        },
      },
    ]);
  });
