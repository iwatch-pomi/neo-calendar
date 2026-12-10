# アドオンストア（Webサイト）

LINE のスタンプショップのように、アドオンと予定パックを Web サイトで見せ、そこからアプリに追加できるようにしたものです。

- サイト：`store/public/`（ビルド不要の HTML・CSS・JS）。Firebase Hosting で公開します。
- アプリはリンク `neocalendar://addon/<アドオンID>` と `neocalendar://pack/<パックID>` で開きます。
  - **アドオン**：アプリの中の紹介画面（プレビューと「オンにする」）が開きます。
  - **予定パック**：中身の確認が出て、「予定パックに追加」でアプリに入ります。予定パックのアドオンがオフなら、オンにします。
- 有料のアドオンは、サイトでは紹介だけです。購入はアプリの中（App Store のサブスクリプション）で行います。

## アドオンと予定パックの違い（App Store のルール）

App Store のルール（審査ガイドライン 2.5.2）で、アプリの外からプログラム（新しい機能）をダウンロードすることはできません。そのため：

| | 追加の仕方 | アプリの更新 |
|---|---|---|
| **予定パック**（データだけ：予定の名前と時間の並び） | サイトに JSON を置くだけ | **いらない** |
| **アドオン**（新しい機能） | アプリに組み込んでリリースする（README の「新しいアドオンを追加するには」） | 必要 |

サイトの「NeoCalendarで追加」は、アプリにすでに入っているアドオンをオンにする入口です。
まだアプリに入っていないアドオンのリンクを開くと、「このアドオンは、アプリを最新にすると使えます」と出ます。

## 公開する（Firebase Hosting）

Windows でもできます。Firebase CLI（`npm install -g firebase-tools`）でログインしたあと、リポジトリのフォルダで：

```bash
firebase deploy --only hosting
```

- デプロイの前に `node store/scripts/copy-previews.mjs` が自動で動き、アプリのプレビュー画像（`assets/addon_previews/`）を `store/public/img/` にコピーします。
- 公開先は `https://<FirebaseのプロジェクトID>.web.app` です。

### アプリにストアの場所を教える

アプリは何も設定しなければ `https://<FIREBASE_PROJECT_ID>.web.app` をストアとして使います。
独自ドメインなど別の場所に置いたときは、Codemagic の環境変数グループ「neocalendar」に **`ADDON_STORE_URL`**（例：`https://store.example.com`）を足してください。

- アプリでは「アドオン」→「他のアドオンを探す」の一番上の「アドオンストアを見る」と、予定パックの画面の「ストアで探す」からストアが開きます。
- 予定パックは、ストアの `/packs/<パックID>.json` からだけ読み込みます。リンクに別の URL を入れても読みに行きません。

### App Store のボタン

アプリを公開したら、`store/public/catalog.json` の `appStoreUrl` に App Store のページの URL を入れて、もう一度デプロイしてください。
空のあいだは「App Store で公開予定」と出ます。

## 予定パックを足す

1. `store/public/packs/<パックID>.json` を作る。パックID は英小文字・数字・`-`・`_` で40文字まで。

   ```json
   {
     "name": "実験の日（PCR → 電気泳動）",
     "items": [
       { "title": "試薬・器具の準備", "offsetMin": 0, "durationMin": 20, "kind": "flex" },
       { "title": "サーマルサイクラー稼働", "offsetMin": 45, "durationMin": 90, "kind": "fixed" }
     ]
   }
   ```

   - `offsetMin`：開始からの分（0〜1440）。`durationMin`：長さの分（5〜720）。
   - `kind`：`flex`（ずらせる予定）か `fixed`（ずらせない予定）。
   - 名前は40文字、項目は30個、タイトルは60文字まで。これを超えるとアプリは取り込みません。
2. `store/public/catalog.json` の `packs` に1つ足す（`id`・`name`・`description`・`tags`・`itemCount`・`spanMin`）。
   `itemCount` は項目の数、`spanMin` は最初の予定の開始から最後の予定の終わりまでの分です。
3. `flutter test test/addon_store_test.dart` で、一覧とパックの中身が合っているか確かめる。
4. `firebase deploy --only hosting`。アプリの更新はいりません。

アプリにも同じパックが見本として入っています（`pubspec.yaml` の `store/public/packs/`）。
デモモードと、ストアの場所が分からないときはこれを使います。新しいパックは、次のアプリの更新で見本にも入ります。

## アドオンを足したとき

アプリに新しいアドオンを足したら、`store/public/catalog.json` の `addons` にも同じ内容（名前・一言・説明・プレビュー）を足してください。
`flutter test test/addon_store_test.dart` が、アプリのアドオンとサイトの紹介が同じかを確かめます。
有料のアドオンは `"paid": true` にします（サイトでは「有料（アプリ内で購入）」と出ます。値段は載せません）。

## 手元で見る

```bash
node store/scripts/copy-previews.mjs
```

```bash
python3 -m http.server 8080 --directory store/public
```

ブラウザで `http://localhost:8080` を開きます。

## iPhone で確かめる

TestFlight のアプリを入れた iPhone の Safari でストアを開き、「NeoCalendarで追加」「NeoCalendarに追加」を押して、アプリが開くか確かめてください。
（`https://` のリンクでアプリを直接開く Universal Links は、Apple の Team ID と Associated Domains の設定が要るので、今は使っていません。）
