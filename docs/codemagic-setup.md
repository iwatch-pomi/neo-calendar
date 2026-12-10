# Mac なしで iOS 版をビルドする（Codemagic）

Codemagic のクラウドの Mac で、ビルド → 署名 → TestFlight へのアップロードまでを自動で行います。
設定は `codemagic.yaml` に書いてあります。ここでは、ブラウザで行う準備を順番に説明します。

## 1. Firebase（ブラウザ）

1. [Firebase コンソール](https://console.firebase.google.com/) で「プロジェクトを作成」する（Google アナリティクスはオフで構いません）。
2. 「アプリを追加」→ **iOS** を選び、Apple バンドル ID に `com.iwatchsan.neocalendar` を入力して登録する。
3. **`GoogleService-Info.plist` をダウンロード** する。次の手順はスキップして構いません。
   このファイルはテキストエディタで開けます。あとで中の値を Codemagic に入力します。
4. 「Authentication」→「始める」→「Sign-in method」で、次の3つを有効にする。
   - メール / パスワード
   - Apple
   - Google
   - **Apple** は、アカウント削除のときに Apple との連携を解除するため、「OAuth コード フローの構成」も入力する（下の「Apple の連携解除の設定」を参照）。
5. 「Firestore Database」→「データベースを作成」→ 本番環境モード、ロケーションは `asia-northeast1`（東京）にする。
6. Firestore の「ルール」タブに、このリポジトリの `firestore.rules` の中身を貼り付けて「公開」する。

### Apple の連携解除の設定（アカウント削除に必要）
1. [developer.apple.com/account](https://developer.apple.com/account) →「Certificates, IDs & Profiles」→ 左の **「Keys」** →「＋」。
2. Key Name に `NeoCalendar Sign in with Apple` などと入れ、**「Sign in with Apple」** にチェック →「Configure」→ Primary App ID に `com.iwatchsan.neocalendar` を選んで「Save」→「Continue」→「Register」。
3. **「Download」で `.p8` ファイルを保存**（一度しかダウンロードできません）。画面の **Key ID** も控える。
4. **Team ID** は developer.apple.com の右上のアカウント名 →「Membership details」で確認できる（10文字の英数字）。
5. **サービス ID を作る**（OAuth コード フローの構成に必要）
   1. Firebase コンソールの「Authentication」→「Sign-in method」→「Apple」を開き、下の方に表示される **コールバック URL**（`https://<プロジェクトID>.firebaseapp.com/__/auth/handler`）を控える。
   2. developer.apple.com →「Identifiers」→「＋」→ **「Services IDs」** →「Continue」。
      - Description：`NeoCalendar Sign In`
      - Identifier：`com.iwatchsan.neocalendar.signin`（アプリの Bundle ID とは別の値にする）
      →「Continue」→「Register」。
   3. 一覧から作ったサービス ID を開き、**「Sign In with Apple」** にチェック →「Configure」。
      - Primary App ID：`com.iwatchsan.neocalendar`
      - Domains and Subdomains：`<プロジェクトID>.firebaseapp.com`
      - Return URLs：手順1で控えたコールバック URL
      →「Next」→「Done」→「Continue」→「Save」。
6. Firebase コンソール →「Authentication」→「Sign-in method」→「Apple」を開き、「**OAuth コード フローの構成**」に次を入力して保存する。
   - Apple チーム ID：Team ID
   - キー ID：Key ID
   - 秘密鍵：`.p8` ファイルをテキストエディタで開き、`-----BEGIN PRIVATE KEY-----` から `-----END PRIVATE KEY-----` までをそのまま貼る
   - サービス ID：手順5で作った `com.iwatchsan.neocalendar.signin`

## 2. App Store Connect の API キー（ブラウザ）

1. [App Store Connect](https://appstoreconnect.apple.com/) →「ユーザとアクセス」→「統合」→「App Store Connect API」を開く。
2. 「チームキー」で「＋」を押し、名前を `Codemagic`、アクセスを **App Manager** にして作成する。
3. 次の3つを控える。
   - **発行者 ID**（Issuer ID）
   - **キー ID**
   - ダウンロードした **`.p8` ファイル**（ダウンロードは一度しかできません）
4. 「マイ App」→ NeoCalendar →「App 情報」に表示される数字の **Apple ID**（例：`6739...`）も控える。

## 3. Codemagic（ブラウザ）

1. [codemagic.io](https://codemagic.io/) に GitHub アカウントでサインアップし、リポジトリ `iwatch-pomi/neo-calendar` へのアクセスを許可する。
2. **API キーを登録**：左メニューの **Settings** を開き、「**Integrations**」の欄にある「**Developer Portal**」の **Connect**（または「Manage keys」→「Add key」）を押す。
   チームを作っている場合は、チームの設定画面の「Integrations」です。見当たらなければ、左下の「Account settings」も確認してください。
   - **Key name は `NeoCalendar`** にする（`codemagic.yaml` と完全に同じ名前。大文字・小文字も同じ）
   - Issuer ID（発行者 ID）、Key ID（キー ID）、API key（`.p8` ファイル）を入力して保存する
3. **署名の証明書を作る**：同じ **Settings** の画面を下へ進み、「**codemagic.yaml settings**」→「**Code signing identities**」→「iOS certificates」→「Generate certificate」で、種類 **Apple Distribution** を作る（API キーは手順2の `NeoCalendar` を選ぶ）。
   - 作った証明書は「Download」で保存しておくと安心です。
   - 「iOS provisioning profiles」→「Fetch profiles」で、`com.iwatchsan.neocalendar` の **App Store** 用プロファイルを取り込む。一覧になければ、ビルド時に自動で作られます。
4. **アプリを追加**：「Add application」→ GitHub →`neo-calendar` → プロジェクトの種類は **Flutter App** を選ぶ。
   設定方法を聞かれたら **codemagic.yaml** を選ぶ。
5. **環境変数を登録**：アプリの「Environment variables」で、**グループ名を `neocalendar`** にして次を追加する。
   API キーなどは「Secure」にチェックを入れる。

   | 変数名 | 値（`GoogleService-Info.plist` の項目） |
   |---|---|
   | `APP_STORE_APPLE_ID` | 手順2-4で控えた数字の Apple ID |
   | `FIREBASE_API_KEY` | `API_KEY` |
   | `FIREBASE_IOS_APP_ID` | `GOOGLE_APP_ID` |
   | `FIREBASE_MESSAGING_SENDER_ID` | `GCM_SENDER_ID` |
   | `FIREBASE_PROJECT_ID` | `PROJECT_ID` |
   | `FIREBASE_STORAGE_BUCKET` | `STORAGE_BUCKET` |
   | `GOOGLE_IOS_CLIENT_ID` | `CLIENT_ID`（Googleでサインインを使う場合） |

6. **ビルドする**：「Start new build」→ ブランチを選ぶ → ワークフロー **「iOS → TestFlight」** を選んで開始する。
   20〜30分ほどで完了し、App Store Connect の「TestFlight」に表示されます（処理にさらに10〜30分かかることがあります）。

## よくあるエラー

| エラー | 対処 |
|---|---|
| Status が `finished with post-processing failed` | ビルドとアップロードは成功しています。App Store Connect の「TestFlight」にビルドがあるか確認してください（失敗したのはベータ版審査への自動提出で、内部テストには不要です） |
| `環境変数 ... が設定されていません` | 手順3-5の変数名・グループ名（`neocalendar`）を確認する |
| `No matching profiles found` | 手順3-3の証明書を作ったか、Bundle ID が `com.iwatchsan.neocalendar` か確認する |
| `Sign in with Apple` の権限エラー | developer.apple.com の Identifiers で、この Bundle ID の「Sign In with Apple」を有効にする |
| アプリを開くとデモモードになる | Firebase の環境変数が空。手順3-5を確認する |
| サインインはできるがデータが保存されない | 手順1-6の Firestore ルールを公開したか確認する |
