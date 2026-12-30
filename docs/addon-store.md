# アドオンストア（Webサイト）

LINE のスタンプショップのように、アドオンと予定パックを Web サイトで見せ、そこからアプリに追加できるようにしたものです。

- サイト：`store/public/`（ビルド不要の HTML・CSS・JS）。Firebase Hosting で公開します。
- アプリはリンク `neocalendar://addon/<アドオンID>` と `neocalendar://pack/<パックID>` で開きます。
  - **アドオン**：アプリの中の紹介画面（プレビューと「オンにする」）が開きます。
  - **予定パック**：中身の確認が出て、「予定パックに追加」でアプリに入ります。予定パックのアドオンがオフなら、オンにします。
- `neocalendar://theme/<着せかえID>` と `neocalendar://icon/<アイコンID>` も使えます。
  - **着せかえ**（色とデザイン）：見本が出て、「この着せかえにする」でアプリ全体の色が変わります。アドオン「着せかえ」がオフなら、オンにします。
  - **アイコン**：「このアイコンにする」で、iPhone のホーム画面のアイコンが変わります（Android はまだ使えません）。
- 有料のアドオンは、サイトでは紹介だけです。購入はアプリの中（App Store のサブスクリプション）で行います。

## アドオンと予定パックの違い（App Store のルール）

App Store のルール（審査ガイドライン 2.5.2）で、アプリの外からプログラム（新しい機能）をダウンロードすることはできません。そのため：

| | 追加の仕方 | アプリの更新 |
|---|---|---|
| **予定パック**（データだけ：予定の名前と時間の並び） | サイトに JSON を置くだけ | **いらない** |
| **着せかえ**（データだけ：色と、角の丸み・予定の見た目） | サイトに JSON を置くだけ | **いらない** |
| **アプリのアイコン**（画像。iPhone はアプリに入っている画像しか使えない） | アプリに画像を入れてリリースする（下の「アイコンを足す」） | 必要 |
| **アドオン**（新しい機能） | アプリに組み込んでリリースする（README の「新しいアドオンを追加するには」） | 必要 |

サイトの「ラボカレで追加」は、アプリにすでに入っているアドオンをオンにする入口です。
まだアプリに入っていないアドオンのリンクを開くと、「このアドオンは、アプリを最新にすると使えます」と出ます。

## 公開する（Firebase Hosting）

Windows でもできます。Firebase CLI（`npm install -g firebase-tools`）でログインしたあと、リポジトリのフォルダで：

```bash
firebase deploy --only hosting
```

- デプロイの前に `node store/scripts/copy-previews.mjs` が自動で動き、アプリのプレビュー画像（`assets/addon_previews/`）を `store/public/img/` にコピーします。
- あわせて `node store/scripts/build-privacy.mjs` が、`docs/privacy-policy.md` からプライバシーポリシーのページ `privacy.html` を作ります（ポリシーを直すときは md だけを直す）。
- 公開先は `https://<FirebaseのプロジェクトID>.web.app` です。

### アプリにストアの場所を教える

アプリは何も設定しなければ `https://<FIREBASE_PROJECT_ID>.web.app` をストアとして使います。
独自ドメインなど別の場所に置いたときは、Codemagic の環境変数グループ「neocalendar」に **`ADDON_STORE_URL`**（例：`https://store.example.com`）を足してください。

- アプリでは「アドオン」→「他のアドオンを探す」の一番上の「アドオンストアを見る」と、予定パックの画面の「ストアで探す」からストアが開きます。
- 予定パックは、ストアの `/packs/<パックID>.json` からだけ読み込みます。リンクに別の URL を入れても読みに行きません。

### App Store のボタン

アプリを公開したら、`store/public/catalog.json` の `appStoreUrl` に App Store のページの URL を（Android 版は `googlePlayUrl` に Google Play のページの URL を）入れて、もう一度デプロイしてください。

`webAppUrl` は Web 版のラボカレの URL です（今は `https://labcale.web.app`）。
- PC でストアのボタン（「ラボカレで着せかえる」など）を押すと、Web 版が `?store=theme/<ID>` 付きで新しいタブに開き、スマホと同じ確認が出ます。
- Web 版を app.labcale.com で開けるようにしたら、ここを書き換えて、もう一度デプロイしてください。
- 空にすると、PC では「スマホで開いてください」の案内だけになります。
- Web 版がストアの `packs/`・`themes/` の JSON を読めるように、`firebase.json` で JSON に `Access-Control-Allow-Origin: *` を付けています（中身は公開してよいデータだけです）。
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

## 着せかえを足す

1. `store/public/themes/<着せかえID>.json` を作る。

   ```json
   {
     "name": "さくら",
     "colors": { "primary": "#D9577F", "background": "#FFFAFB" },
     "design": { "corner": "round", "events": "fill" }
   }
   ```

   - `primary`：メインカラー（ボタン・ずらせる予定など）。ボタンの文字は白なので、**白い文字が読める濃さ**（コントラスト 3:1 以上）でないと、アプリは取り込みません。
   - `background`：背景（なくてもよい。白）。文字はチャコールなので、**白に近い明るい色**だけ使えます。
   - `corner`：角の丸み。`round`（まるい）・`normal`（ふつう）・`square`（かっちり）。
   - `events`：ずらせる予定の見た目。`fill`（塗り）・`outline`（枠線）。
   - そのほかの色（薄い色・枠の色など）は、アプリが `primary` と `background` から作ります。
2. `store/public/catalog.json` の `themes` に1つ足す（`id`・`name`・`description`・`tags` と、JSON と同じ `primary`・`background`・`corner`・`events`）。
3. `flutter test test/theme_addon_test.dart` で、一覧と中身が合っているか、アプリで取り込めるかを確かめる。
4. `firebase deploy --only hosting`。アプリの更新はいりません。

追加した着せかえはアカウントに保存され、ほかの端末でも同じ見た目になります。

## アイコンを足す（アプリの更新が必要）

App Store のルールで、iPhone のアイコンはアプリに入っている画像からしか選べません。

1. 1024×1024 の PNG（透明なし）を用意し、`ios/Runner/Assets.xcassets/AppIcon<名前>.appiconset/` に置く（今あるものの `Contents.json` をまねる）。
   Xcode の設定 `ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES` で、ここにあるアイコンはすべてアプリに入ります。
2. アプリで見せる小さい画像（192×192）を `assets/app_icons/<アイコンID>.png` に置く。
3. `lib/features/addons/theme/app_icons.dart` の `appIcons` に1行足す。
4. `store/public/catalog.json` の `icons` に同じ ID と名前を足す（画像はデプロイのときに自動でコピーされます）。
5. `flutter test test/theme_addon_test.dart`。

## アドオンを足したとき

アプリに新しいアドオンを足したら、`store/public/catalog.json` の `addons` にも同じ内容（名前・一言・説明・プレビュー）を足してください。
`flutter test test/addon_store_test.dart` が、アプリのアドオンとサイトの紹介が同じかを確かめます。
有料のアドオンは `"paid": true` にします（サイトでは「有料（アプリ内で購入）」と出ます。値段は載せません）。

## 手元で見る

```bash
node store/scripts/copy-previews.mjs
```

```bash
node store/scripts/build-privacy.mjs
```

```bash
python3 -m http.server 8080 --directory store/public
```

ブラウザで `http://localhost:8080` を開きます。

## iPhone で確かめる

TestFlight のアプリを入れた iPhone の Safari でストアを開き、「ラボカレで追加」「ラボカレに追加」を押して、アプリが開くか確かめてください。
（`https://` のリンクでアプリを直接開く Universal Links は、Apple の Team ID と Associated Domains の設定が要るので、今は使っていません。）
