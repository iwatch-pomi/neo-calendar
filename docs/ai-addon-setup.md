# 有料プラン（AIアシスタント・Googleカレンダー連携）のセットアップ

有料プランは2つです。**Googleカレンダー連携はすべての有料プランで使えます**（未加入では使えません）。

| プラン | 月額 | Googleカレンダー連携 | AIアシスタント |
|---|---|---|---|
| ミニ | 150円 | ○ | ― |
| ライト（おすすめ） | 480円 | ○ | ○（1日5回・月60回ほど） |

> **注意：** プランの確認は Cloud Functions（`aiStatus`）で行うため、下の手順5のデプロイと手順6〜7の設定が済むまでは、
> Googleカレンダー連携も「未加入」として止まります。今 Googleカレンダー連携を使っている場合は、
> このバージョンを TestFlight に出す前にセットアップを済ませてください。

Web 版（Stripe）での販売は [web-billing-setup.md](web-billing-setup.md) にあります。この文書は iPhone の分です。

有料プランは、次の4つの仕組みで動きます。

| 部品 | 役割 |
|---|---|
| **Cloud Functions**（このリポジトリの `functions/`） | AI（Claude）を呼ぶサーバー。予算・回数の上限、プランの確認もここで行う |
| **Anthropic の API** | AI「Claude」。API キーは Cloud Functions の中にだけ置く（アプリには入れない） |
| **App Store のサブスクリプション** | 2つのプラン（ミニ 150円／ライト 480円・月額） |
| **RevenueCat** | 購入・更新・解約の管理。サーバーが RevenueCat に問い合わせてプランを決める |

> 鍵（API キー・シークレット）は、チャットやリポジトリに書かないでください。
> 入れる場所は **Firebase の Secret Manager**（コマンドで入力）と **Codemagic の環境変数** だけです。

---

## 1. Firebase を Blaze プランにする

Cloud Functions は従量課金の **Blaze プラン** が必要です（少しの利用なら無料枠に収まります）。

1. [Firebase コンソール](https://console.firebase.google.com/) → プロジェクト → 左下の「アップグレード」→ Blaze。
2. Google Cloud の「予算とアラート」で、月の予算（例：1,000円）とメールの通知を設定しておくと安心です。

## 2. Anthropic の API キーを作る

1. [Claude Console](https://console.anthropic.com/) にサインインし、組織を作る。
2. **Billing** でクレジットを購入し、**Limits** で月の上限（例：$30）を決める。
3. **API Keys** → Create Key。表示された鍵は、次の手順でそのまま Firebase に入れます（メモ帳などに保存しない）。

## 3. Windows パソコンにツールを入れる（初回だけ）

1. [Node.js](https://nodejs.org/) の **22**（LTS）を入れる。
2. PowerShell を開いて、Firebase のツールを入れてログインする。

   ```bash
   npm install -g firebase-tools
   ```

   ```bash
   firebase login
   ```

3. このリポジトリのフォルダで、使う Firebase プロジェクトを選ぶ。

   ```bash
   firebase use --add
   ```

## 4. 鍵を Secret Manager に入れる

それぞれ実行すると入力を求められるので、そこに貼り付けます（画面には表示されません）。

```bash
firebase functions:secrets:set ANTHROPIC_API_KEY
```

```bash
firebase functions:secrets:set REVENUECAT_SECRET_KEY
```

```bash
firebase functions:secrets:set REVENUECAT_WEBHOOK_AUTH
```

| 名前 | 入れる値 |
|---|---|
| `ANTHROPIC_API_KEY` | 手順2の API キー |
| `REVENUECAT_SECRET_KEY` | RevenueCat の **シークレット API キー**（手順7で作る。API のバージョンは **v1**） |
| `REVENUECAT_WEBHOOK_AUTH` | 自分で決めた長いランダムな文字列（パスワード生成などで作る）。手順7の webhook にも同じ値を入れる |

RevenueCat の設定がまだなら、先に `ANTHROPIC_API_KEY` だけ入れ、残りは手順7のあとで入れてもかまいません
（入れるまで、プランは「未加入」として扱われます）。

## 5. デプロイする

```bash
cd functions
```

```bash
npm ci
```

```bash
npm test
```

```bash
cd ..
```

```bash
firebase deploy --only functions,firestore:rules
```

デプロイすると、次の関数ができます（地域は東京 `asia-northeast1`）。

| 関数 | 内容 |
|---|---|
| `aiChat` | AIチャット（予定の作成・移動・削除。変更はアプリに返し、アプリが反映する） |
| `aiBrief` | 「AIで更新」：その日のおすすめ |
| `aiQuote` | ストイックのひと言 |
| `aiStatus` / `aiRefreshPlan` | プランと残りの確認（Googleカレンダー連携を使えるかもここで確かめる） |
| `revenuecatWebhook` | RevenueCat からの知らせ（購入・更新・解約） |
| `aiCleanupOnDelete` | アカウント削除のとき、AI のデータなども消す |
| `webPush` / `webPushSend` / `webPushPlan` | Web 版の予定の通知（[web-push-setup.md](web-push-setup.md)） |

`revenuecatWebhook` の URL は、デプロイの最後に表示されます
（`https://asia-northeast1-<プロジェクトID>.cloudfunctions.net/revenuecatWebhook`）。

### 全員の AI の費用の上限（任意）

万一の不具合や悪用に備えて、全員の AI の費用が1日 **$50** を超えると AI を止めます。
変えるときは `functions/.env` に書いてデプロイし直します（`off` で上限なし）。

```
AI_DAILY_LIMIT_USD=50
```

## 6. App Store Connect でサブスクリプションを作る

1. **ビジネス**（契約／税金／口座）で「有料アプリ」の契約を結び、税金と銀行口座を登録する（これが済まないと購入できません）。
2. アプリ → **サブスクリプション** → サブスクリプショングループを作る（例：「NeoCalendar 有料プラン」）。
3. グループの中に、自動更新サブスクリプションを2つ作る。**製品 ID はこのとおりに**（アプリはこの名前でプランを見分けます）。

   | 参照名 | 製品 ID | 期間 | 価格（日本） |
   |---|---|---|---|
   | ミニ | `neocalendar_mini_monthly` | 1か月 | 150円 |
   | ライト | `neocalendar_ai_plus_monthly` | 1か月 | 480円 |

   グループ内の順位は、ライト → ミニ の順に上にする（アップグレード・ダウングレードが正しく動く）。
   スタンダード・プロをすでに作ってある場合は、審査に出さずにそのまま置いておけば大丈夫です
   （RevenueCat の Offering に入れなければ、アプリには出ません。プロを戻すときに使えます）。
4. それぞれに表示名・説明（日本語）と、審査用のスクリーンショット（`docs/screenshots/15_ai_plans.png` など）を入れる。
5. **ユーザーとアクセス → 統合 → アプリ内課金** で「アプリ内課金キー」（.p8）を作ってダウンロードする（RevenueCat に渡す）。

## 7. RevenueCat を設定する

1. [RevenueCat](https://app.revenuecat.com/) でプロジェクトを作り、**App Store** のアプリを追加する（Bundle ID：`com.iwatchsan.neocalendar`）。手順6の .p8 キーをアップロードする。
2. **Products**：App Store の2つの製品を読み込む。
3. **Entitlements**：ID が `mini`・`plus` の2つを作り、それぞれに同じ名前のプランの製品を1つずつ付ける
   （`mini` ← `neocalendar_mini_monthly`、`plus` ← `neocalendar_ai_plus_monthly`）。
4. **Offerings**：`default` を作って **Current** にし、2つの製品をパッケージとして入れる
   （パッケージは Custom にして、ID を `mini`・`plus` にしておくと確実です）。
5. **API keys**：
   - **公開 API キー**（`appl_` で始まる）→ Codemagic の環境変数 `REVENUECAT_IOS_API_KEY`（グループ `neocalendar`）。これは秘密の鍵ではありません。
   - **シークレット API キー**（バージョン v1）→ 手順4の `REVENUECAT_SECRET_KEY`。
6. **Project settings → General → Restore behavior** を **「Transfer if there are no active subscriptions」** にする（**公開前に必ず**）。
   - 初めの設定（Transfer to new App User ID）のままだと、同じ iPhone でラボカレの別のアカウントに切り替えて「購入を復元」や購入をしたとき、
     加入中のプランがそちらへ移り、**元のアカウントでは（Web 版でも）使えなくなります**。
   - 「Keep with original App User ID」にはしません。解約したあと別のアカウントで加入し直した人が、請求だけされて使えないことがあるためです。
   - アカウントを削除した人は、サーバー（`aiCleanupOnDelete`）が RevenueCat のユーザーも消すので、作り直したアカウントで「購入を復元」できます。
7. **Integrations → Webhooks**：
   - URL：手順5の `revenuecatWebhook` の URL
   - Authorization header value：手順4の `REVENUECAT_WEBHOOK_AUTH` と同じ値

## 8. プライバシーポリシーと App Store の表示

1. `docs/privacy-policy.md` の「お問い合わせ」に連絡先を入れ、ストアサイトと一緒に公開する。

   ```bash
   firebase deploy --only hosting
   ```

   `https://<プロジェクトID>.web.app/privacy.html` に公開されます（`docs/privacy-policy.md` から自動で作られます）。
   アプリのプランの画面などの「プライバシーポリシー」も、何も設定しなければこのページを開きます
   （別の場所に置くときだけ、Codemagic の環境変数 `PRIVACY_POLICY_URL` に URL を入れる）。
2. その URL を、App Store Connect の「プライバシーポリシー URL」に入れる。
3. App Store Connect の **App のプライバシー** に、次を追加する。
   - ユーザーコンテンツ（その他のユーザーコンテンツ）：AI への依頼・予定のタイトル（アプリの機能のため、ユーザーに関連付けられる、トラッキングなし）
   - 購入（購入履歴）：プランの確認のため
4. 審査メモに「AIアシスタントと Googleカレンダー連携はアドオン画面でオンにし、サンドボックスで購入して確認できます」と書く。

## 9. 確かめる

> TestFlight の定期購入は、プランの期間に関係なく **1日ごとに更新され、6回まで**で自動更新が止まります（Apple の決まり）。
> 1週間ほどで未加入に戻るのは正常です。本番では1か月ごとに更新されます。

1. Codemagic でビルドし、TestFlight で iPhone に入れる。
2. iPhone の「設定」→ App Store → **サンドボックスアカウント** でテスト用の Apple ID にサインインしておく。
3. アプリ → アドオン → AIアシスタントをオン → 開く → 同意 → プランを見る → 購入（サンドボックスなので請求されません）。
4. 「明日の10時から資料作成2時間」と送って、予定が入り［元に戻す］で消えることを確かめる。
5. Googleカレンダー連携：未加入では「有料プランで使えます」と出ること、ミニに加入すると接続・同期できること、
   ミニでは AIチャットが「ライト以上で使えます」になることを確かめる。
6. Firebase コンソール → Functions → ログで、エラーが出ていないかを見る。

## AI の使い方と費用の目安

| モード | AI | 使える プラン |
|---|---|---|
| 節約 | 決まった形の依頼（「15分延長」「14時から会議1時間」など）は AI を使わずに処理。それ以外は Haiku | ライト |
| 通常 | Haiku（難しい依頼だけ Sonnet） | ライト |
| 強化 | Sonnet | ライト |

最大モード（Opus）と「詳しい版」の AIブリーフの仕組みは残してありますが、今は使えるプランがありません。

1人あたりの AI の予算（米ドル）は `functions/src/plans.ts` で決めています。
App Store の手数料（30%）と為替（1ドル200円）、API の値上げ（3割）を見込んでも赤字にならない額です（`functions/test/plans.test.ts`）。

## 上のプラン（プロ）を戻すとき

AI をもっと使いたいという要望が出てきたら、もとのスタンダードの中身を「プロ」として戻します。

1. `functions/src/plans.ts` に `pro` を足す（目安：月額 980円・AI の予算 月2ドル／1日0.2ドル・「AIで更新」は回数の制限なしの詳しい版）。
   必要なら `modes` に `max` を入れて最大モードも使えるようにする。値段は `npm test` の「赤字にならない」テストで確かめる。
2. アプリの `AiPlan`（`lib/features/addons/ai/ai_models.dart`）に `pro` を足し、最大モードを入れるなら `AiMode.offered` にも足す。
3. App Store Connect に `neocalendar_ai_pro_monthly` を作り、グループのいちばん上に置く。RevenueCat にエンタイトルメント `pro` と、Offering のパッケージを足す。

### 購入が消えないことの確認（公開前に）

1. アカウント A で加入する → Web 版に A でサインインし、有料機能を使えること。
2. アプリをサインアウトし、アカウント B でサインインする → 未加入と出ること。「購入を復元」を押すと、別のアカウントで加入していると知らせること。
3. 「このまま続ける」を押しても移らないこと（「別のアカウントで使われています」と出る）。
4. A に戻す → アプリでも Web 版でも、加入中のままであること。
