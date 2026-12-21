# Web 版の公開（ラボカレ）

iPhone 版と同じコードを、ブラウザで使える Web 版として Firebase Hosting に公開します。
データは iPhone 版と同じ Firebase なので、同じアカウントでサインインすれば同じ予定が見られます。

- 公開先：まずは `https://labcale.web.app`。旧サービスを止めたら `labcale.com` をつなぐ（下の「独自ドメイン」）。
- ビルドと公開は Codemagic のワークフロー **Web → Firebase Hosting** で行う（Windows に Flutter を入れなくてよい）。
- ストアサイト（`https://<プロジェクトID>.web.app`）は、これまでどおり `npx firebase-tools deploy --only hosting` で公開する（Web 版とは別のサイト）。

## Web 版でできること・できないこと
| 機能 | Web 版 |
|---|---|
| 予定・ToDo・+15分・アドオン | iPhone 版と同じ |
| サインイン（メール・Apple・Google） | 使える（小さなウィンドウが開く） |
| 有料プラン | **加入は iPhone アプリだけ**。iPhone で加入したプランは Web でも使える |
| AIアシスタント | 使える（ライトプラン） |
| Googleカレンダー連携 | 使える。ただし Google の確認は1時間ほどで切れるので、切れたら画面の上の「Googleと同期する」を押す |
| 通知・ホーム画面のアイコン変更 | 使えない（iPhone アプリの機能） |

## 1. Firebase に「ウェブアプリ」を追加する
1. [Firebase コンソール](https://console.firebase.google.com/) → プロジェクト → 左上の歯車 → **プロジェクトの設定**。
2. 「マイアプリ」の **アプリを追加** → **ウェブ（`</>`）**。
3. ニックネームに `ラボカレ Web` と入れる。「Firebase Hosting も設定する」は**チェックしない**。→ **アプリを登録**。
4. 表示された `firebaseConfig` のうち、次の2つを控える（どちらも公開されて問題ない値です）。
   - `apiKey` → `FIREBASE_WEB_API_KEY`
   - `appId`（`1:...:web:...`）→ `FIREBASE_WEB_APP_ID`

## 2. 公開先のサイトを作る
1. Firebase コンソールの左のメニュー → **Hosting**。
2. 一番下の **別のサイトを追加** → サイト ID に `labcale` と入れて追加する。
   - 使われていて作れないときは、`labcale-app` などにして、手順5の `WEB_HOSTING_SITE` にその ID を入れる。

## 3. サインインできるドメインに追加する
1. Firebase コンソール → **Authentication** → **設定** → **承認済みドメイン**。
2. **ドメインの追加** で `labcale.web.app`（手順2で別の ID にしたら、それ）を追加する。

## 4. Google のウェブ クライアントを設定する（Googleカレンダー連携用）
1. [Google Cloud コンソール](https://console.cloud.google.com/) → プロジェクト `neocalendar-b00ab` → **API とサービス** → **認証情報**。
2. 「OAuth 2.0 クライアント ID」の **Web client (auto created by Google Service)** を開く。
3. **承認済みの JavaScript 生成元** に `https://labcale.web.app` を追加して **保存**。
4. 画面右上の **クライアント ID**（`….apps.googleusercontent.com`）を控える → `GOOGLE_WEB_CLIENT_ID`。

## 5. 公開用の鍵（サービスアカウント）を作る
Codemagic が Firebase Hosting に公開するための鍵です。**チャットやリポジトリには貼らないでください。**
1. Google Cloud コンソール → **IAM と管理** → **サービスアカウント** → **サービスアカウントを作成**。
2. 名前：`codemagic-hosting` → **作成して続行**。
3. ロールに **Firebase Hosting 管理者** と **API キー閲覧者** を追加 → **完了**。
4. 作ったアカウントを開き → **鍵** タブ → **鍵を追加** → **新しい鍵を作成** → **JSON** → **作成**。JSON ファイルがダウンロードされる。
5. JSON ファイルをメモ帳で開き、中身を全部コピーする（次の手順で使ったら、ファイルは消して構いません）。

## 6. Codemagic に値を入れる
**App settings → Environment variables** で、グループ `neocalendar` に追加する。

| Variable name | 値 | Secure |
|---|---|---|
| `FIREBASE_WEB_API_KEY` | 手順1の `apiKey` | オフでよい |
| `FIREBASE_WEB_APP_ID` | 手順1の `appId` | オフでよい |
| `GOOGLE_WEB_CLIENT_ID` | 手順4のクライアント ID | オフでよい |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | 手順5の JSON の中身全部 | **オン** |
| `WEB_HOSTING_SITE` | （手順2で `labcale` 以外にしたときだけ）サイト ID | オフでよい |

`FIREBASE_PROJECT_ID`・`FIREBASE_MESSAGING_SENDER_ID`・`FIREBASE_STORAGE_BUCKET` は iPhone 版で入れたものをそのまま使います。

## 7. ビルドして公開する
1. Codemagic → neo-calendar → **Start new build**。
2. Branch：`claude/sharp-cray-tfxo3b`、Workflow：**Web → Firebase Hosting** → **Start new build**。
3. 5〜10分で終わり、ログの最後に `公開しました → https://labcale.web.app` と出る。
4. PC のブラウザで開いて、サインイン・予定の作成・Googleカレンダー連携を試す。

コードを更新したときは、手順7をもう一度行えば公開し直せます。

## うまくいかないとき
| 症状 | 確かめること |
|---|---|
| ビルドが `環境変数 … が設定されていません` で止まる | 手順6の変数名とグループ名 |
| 公開で `Permission denied` / `403` | 手順5のロール。直らなければログを送ってください |
| サインインで `auth/unauthorized-domain` | 手順3の承認済みドメイン |
| Googleカレンダーの接続で `origin_mismatch` | 手順4の JavaScript 生成元（`https://` から、末尾の `/` なし） |
| 「Web 版の Googleカレンダー連携は、まだ設定が済んでいません」 | `GOOGLE_WEB_CLIENT_ID` を入れてビルドし直す |
| 画面がデモモードになる | `FIREBASE_WEB_API_KEY`・`FIREBASE_WEB_APP_ID` |

## 独自ドメイン（labcale.com）にする（旧サービスを止めたあと）
1. Firebase コンソール → **Hosting** → サイト `labcale` → **カスタムドメインを追加** → `labcale.com`。
2. 表示された DNS レコード（A レコードなど）を、ドメインを買ったところの DNS 設定に入れる（今の旧サービス向けのレコードは消す）。反映には数時間かかることがある。
3. 次の3か所に `labcale.com` を足す。
   - 手順3の承認済みドメイン
   - 手順4の JavaScript 生成元（`https://labcale.com`）
   - Google Cloud の OAuth 同意画面 → **ブランディング** → 承認済みドメイン
