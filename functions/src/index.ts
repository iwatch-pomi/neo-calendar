import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import * as functionsV1 from "firebase-functions/v1";
import { defineSecret } from "firebase-functions/params";
import { HttpsError, onCall, onRequest, type CallableRequest, type FunctionsErrorCode } from "firebase-functions/v2/https";
import { currentPlan, deleteSubscriber, refreshPlan, userIdsFromEvent, verifyWebhookAuth } from "./billing";
import { cleanupUser } from "./cleanup";
import { rateLimit } from "./guards";
import { describeError, handleBrief, handleChat, handleQuote, handleStatus, type Deps } from "./handlers";
import { FirestoreStore } from "./store/firestore";
import { FirestoreCalendarSource } from "./store/firestore-source";

// ラボカレの AIアシスタント（有料アドオン）のサーバー。
// アプリは Firebase の callable（ログインしたユーザーだけ）で呼ぶ。鍵（Anthropic・RevenueCat）はここにだけ置く。
// 鍵は Secret Manager に入れる：firebase functions:secrets:set ANTHROPIC_API_KEY など（docs/ai-addon-setup.md）

initializeApp();
const db = getFirestore();
const store = new FirestoreStore(db);

const ANTHROPIC_API_KEY = defineSecret("ANTHROPIC_API_KEY");
/** RevenueCat の「シークレット API キー」（REST API v1 でプランを読む） */
const REVENUECAT_SECRET_KEY = defineSecret("REVENUECAT_SECRET_KEY");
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

/** RevenueCat の webhook の Authorization ヘッダーに入れる値（管理画面で同じ値を設定する） */
const REVENUECAT_WEBHOOK_AUTH = defineSecret("REVENUECAT_WEBHOOK_AUTH");

const REGION = "asia-northeast1";
const callOptions = {
  region: REGION,
  // budget.ts の AI_TIME_LIMIT_MS（100秒）より長くする
  timeoutSeconds: 120,
  memory: "512MiB" as const,
  secrets: [ANTHROPIC_API_KEY, REVENUECAT_SECRET_KEY],
  // 同時に動かす数の上限（費用の暴走を防ぐ）
  maxInstances: 20,
};

function depsFor(req: CallableRequest): Deps {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "ログインしてください");
  return {
    store,
    userId: uid,
    source: new FirestoreCalendarSource(db, uid),
    plan: () => currentPlan(store, uid, { apiKey: REVENUECAT_SECRET_KEY.value() }),
  };
}

/** 中のエラーを、アプリに見せるエラーにする（思わぬエラーの中身は見せない） */
async function run<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (err) {
    if (err instanceof HttpsError) throw err;
    const known = describeError(err);
    if (known) throw new HttpsError(known.code as FunctionsErrorCode, known.message, known.details);
    console.error(err);
    throw new HttpsError("internal", "AIの処理中にエラーが発生しました。時間をおいてもう一度お試しください");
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
    await refreshPlan(store, deps.userId, { apiKey: REVENUECAT_SECRET_KEY.value() });
    return handleStatus(deps);
  }),
);

/** RevenueCat の webhook（購入・更新・解約・返金など）。届いたら、そのユーザーのプランを読み直す */
export const revenuecatWebhook = onRequest(
  { region: REGION, secrets: [REVENUECAT_SECRET_KEY, REVENUECAT_WEBHOOK_AUTH], timeoutSeconds: 30, memory: "256MiB", maxInstances: 5 },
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
        await refreshPlan(store, uid, { apiKey: REVENUECAT_SECRET_KEY.value() });
      }
      res.status(200).send("ok");
    } catch (err) {
      console.error("webhook でプランを読み直せませんでした", err);
      // RevenueCat がやり直す
      res.status(500).send("retry");
    }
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
  .runWith({ timeoutSeconds: 300, secrets: [REVENUECAT_SECRET_KEY] })
  .auth.user()
  .onDelete(async (user) => {
    const uid = user.uid;
    await cleanupUser([
      { name: "revenuecat", run: () => deleteSubscriber(uid, { apiKey: REVENUECAT_SECRET_KEY.value() }) },
      { name: "aiAccounts", run: () => store.deleteAccount(uid) },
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
