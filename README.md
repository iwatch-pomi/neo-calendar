# ラボカレ

**予定が崩れても、計画を立て直せる。**

予定に入っていないToDoは溜まるだけで、いつまでも消化されない。
ラボカレは ToDo をカレンダー上の「時間」に置くことで、確実に消化できるようにするカレンダーアプリです。
実験・ゼミ・授業で予定が崩れやすい、研究室の学生・研究者向けに打ち出しています（機能は誰でも使えます）。
iPhone 版を先行して開発し、同じコード（Flutter）で Android 版も出します。

| ホーム（リスト） | +15分 で自動調整 | ホーム（タイムライン） | 検索 | タスク |
|---|---|---|---|---|
| ![](docs/screenshots/01_home.png) | ![](docs/screenshots/02_shift.png) | ![](docs/screenshots/10_timeline.png) | ![](docs/screenshots/11_search.png) | ![](docs/screenshots/03_tasks.png) |

| カレンダー（月） | カレンダー（週） | アドオン一覧 | 予定の自動調整（設定） | ＋ボタン横に収納 |
|---|---|---|---|---|
| ![](docs/screenshots/04_calendar_month.png) | ![](docs/screenshots/05_calendar_week.png) | ![](docs/screenshots/06_addons.png) | ![](docs/screenshots/12_shift_addon.png) | ![](docs/screenshots/13_shift_tucked.png) |

| 複数予定の一括登録 | 微生物実験の培養管理 | 設定 | AIアシスタント | 有料プラン |
|---|---|---|---|---|
| ![](docs/screenshots/07_plan_pack.png) | ![](docs/screenshots/08_culture.png) | ![](docs/screenshots/09_settings.png) | ![](docs/screenshots/14_ai_chat.png) | ![](docs/screenshots/15_ai_plans.png) |

| アドオンストア（サイト） | 予定パック（サイト） | ストアから追加（アプリ） | 他のアドオンを探す |
|---|---|---|---|
| ![](docs/screenshots/16_store.png) | ![](docs/screenshots/17_store_pack.png) | ![](docs/screenshots/18_store_pack_import.png) | ![](docs/screenshots/19_addon_more.png) |

| 着せかえ（さくら） | 着せかえ（サイト） | 着せかえのページ（サイト） | Googleカレンダー連携の設定 |
|---|---|---|---|
| ![](docs/screenshots/20_theme.png) | ![](docs/screenshots/21_store_themes.png) | ![](docs/screenshots/22_store_theme.png) | ![](docs/screenshots/23_google_mode.png) |

## デザイン
白をメインに、色ではなく **情報の配置と文字のメリハリ** で見せるデザインです。iOS標準アプリのような自然さを目指しています。
- 背景は純白、メインカラーは落ち着いたグリーン（`#18A783`）、文字はチャコール（`#202124`）
- **ずらせない予定**：白＋薄いグレーの枠＋「（固定）」
- **ずらせる予定**：ごく薄いグリーン（進行中は緑のチェック）
- **完了した予定**：ごく薄い水色
- 選択中の日付・タブ・絞り込み、主要ボタンだけをグリーンにし、ほかは白とグレー

## 特徴

### 1. 「ずらせない予定」と「ずらせる予定」（アドオン「予定の自動調整」）
- 想定より時間がかかったら **+5分 / +15分 / +30分 / 指定** を押すだけで、今以降のずらせる予定が **まとめて後ろへ** ずれます。
  - 今やっている作業は終了時刻が延びます。
  - ずらせない予定にぶつかる予定は、その **後ろの空き時間へ自動で回り込みます**。
  - その日に収まらない予定は「明日へ回す」「タスクに戻す」「そのまま」から選べます。
  - すべての操作は「元に戻す」で取り消せます。
- この機能はアドオンになっていて（最初から有効）、アドオンの設定で表示方法を選べます。
  - **画面下のバー**：今日の画面の下に1行の控えめなバーを出す
  - **＋ボタンの横に収納**：普段は隠し、時計ボタンを押したときだけ出す

### 2. ホーム：リストとタイムライン
- **リスト**：時刻と予定カードを縦に並べ、30分以上の隙間に「空き」の行、今の位置に「いま」の線を出します。空きの行をタップするとその時刻に予定やタスクを入れられます。
- **タイムライン**（既定）：時間の長さに比例した縦の表示。長押しで移動、下端のつまみで長さを変更できます。
- 右上のボタン、または設定の「ホームの表示」で切り替えます。
- 右上の **検索** で、前後3か月の予定とすべてのタスクをタイトルで探せます。

### 3. タスク（ToDo）は予定へ
- ToDo は「かかりそうな時間」と一緒に登録します。
- 未配置の件数を常に表示し、「予定にしないと溜まるだけ」を見える化します。
- 「すべて / 今日 / 未配置 / 完了」で絞り込み。予定に入ったタスクには「今日 14:00」のように配置先が出ます。
- **今日へ**：今以降の最初の空き時間に入れる。
- **クイック追加**：実験タスク・レポート作成・メール対応をよく使う所要時間つきで追加。
- **空き時間にまとめて入れる**：今日の空き時間（9:00〜20:00）に、期限・優先度順で一括配置する。

### 4. 画面構成
下部タブは **ホーム**／**タスク**／**カレンダー**（月・週）／**アドオン**／**設定**（アカウント、予定の通知、ホームの表示、週の開始曜日）。ライトテーマのみです。

### 5. 予定の通知
設定の「予定の通知」で、**ずらせない予定／ずらせる予定（タスク）／Googleカレンダーの予定／ルーティンの予定** のそれぞれについて、通知するかと、いつ通知するか（予定の時刻・5分前・1時間前・1日前など。自分で「45分前」「3時間前」なども入力可）を決められます。1種類につき5つまで、複数のタイミングで通知できます。
- **予定ごと** にも決められます：予定の編集画面の「通知」で、いつもどおり（種類の設定）／この予定だけ決める（例：30分前と5分前）／この予定は通知しない、を選べます。ルーティンはルーティンの編集画面で、そのルーティンの予定すべてに設定できます。予定ごとの設定はアカウントに保存され、ほかの端末にも同期します。
- 既定：ずらせない予定は10分前、ずらせる予定は予定の時刻、ルーティンは10分前。Googleカレンダーの予定は、Google のアプリからも届くことが多いので最初はオフ。
- 通知は端末に予約します（8日先までの予定・最大60件。iOS の予約の上限が64件のため）。予定の追加・変更・+15分のずらし、アプリを開いたときに予約し直します。完了した予定・始めた予定は通知しません。
- Web 版では、端末に予約できないので、サーバー（Cloud Functions）が時刻に合わせて送ります（Web プッシュ。[docs/web-push-setup.md](docs/web-push-setup.md)）
- 通知を押すと、その日のホームが開きます。設定は端末ごとに保存します（通知の許可が端末ごとのため）。

### 6. アドオン（カレンダーを自分向けにカスタム）
アドオン一覧から必要な機能だけをオンにできます。現在は組み込みのアドオンのみです。
各アドオンには使い方の分かるプレビュー画像があり、押すと大きく見られます。
一覧の下の「他のアドオンを探す」からは、ほしいアドオンを開発者に送れます（下の「アドオンの要望を読む」）。

**アドオンストア**：アドオンと予定パックを、LINE のスタンプショップのような Web サイトで見せ、そこからアプリに追加できます。
予定パックと着せかえ（どちらもデータだけ）はサイトに置くだけで、アプリを更新せずに配れます。新しい機能のアドオンはアプリの更新で届けます。
公開の仕方とパックの足し方は [docs/addon-store.md](docs/addon-store.md)。

| アドオン | 内容 |
|---|---|
| **予定の自動調整** | 上記の一括ずらし。表示方法（画面下のバー／＋ボタンの横に収納）を設定できます。 |
| **Googleカレンダー連携**（有料） | Googleカレンダーの予定を **ずらせない予定** として取り込みます（取り込むカレンダーは選択可能）。最初に **見るだけ／編集する** を選びます。「編集する」ならラボカレでの時間・タイトルの変更や削除を Google にも反映し、ラボカレで作った予定を Google に追加することもできます（追加しない／ずらせない予定だけ／ずらせる予定も、追加先のカレンダーも選択可能）。**すべての有料プラン**で使えます（連携だけのミニ 150円/月から）。設定は [docs/google-calendar-setup.md](docs/google-calendar-setup.md)。 |
| **複数予定の一括登録**（予定パック） | 「実験の日」「出張準備」など、複数の予定を相対時刻のテンプレートとして保存し、ボタン一つで **1つ1つ分かれた予定として** 一括登録します。登録した予定はグループとしてまとめて移動・削除できます。 |
| **ルーティン（時間割）** | 「月・水 9:00–10:30 線形代数」「毎週木曜 ゼミ」のように、**曜日ごとにくり返す予定** を登録します。時間割のような一覧で見られ、ルーティンごとに **カレンダーでの色（8色）と濃さ（薄め／ふつう／濃いめ）** を選べます。学期などの期間も設定可能。予定は今日から8週間先まで作り、アプリを開くたびに先の分を足します。ルーティンを変えると、これからの予定だけ作り直します（終わった予定・完了した予定はそのまま）。1回だけの休みは、その日の予定を消すだけ（消した回は戻りません）。ルーティンの予定は Googleカレンダーには追加しません。 |
| **着せかえ** | カレンダーの色を「さくら」「オーシャン」などに着せかえます（アプリ全体の色が変わります）。角の丸み（まるい／ふつう／かっちり）と、ずらせる予定の見た目（塗り／枠線）も選べます。iPhone ではホーム画面のアイコンも8種類から選べます。新しい着せかえはアドオンストアから追加でき、アカウントに保存されます。 |
| **AIアシスタント**（有料） | 「明日 資料作成2時間」「今日の残りを組み直して」「受信箱のToDoを午後に並べて」と話しかけるだけで、AI（Claude）が **ずらせない予定はそのままに、ずらせる予定とToDoを15分単位で** 組み立てます。変更はいつもの操作と同じく［元に戻す］で取り消せます。ホームには今日のおすすめを出し、「AIで更新」でAIが考え直します。AIへのカスタム指示、やさしい／ストイックの口調、ストイックの時間帯のひと言にも対応。プランはライト 480円（月額、App Store のサブスクリプション。Googleカレンダー連携つき）。Googleカレンダー連携だけのミニ 150円もあります。設定は [docs/ai-addon-setup.md](docs/ai-addon-setup.md)。 |
| **微生物実験の培養管理** | 元株から継代した培養を **系統ツリー**（元株が上、継代先が下）で表示。培養を選んで「継代する」と、何本に分けるか・容器（シャーレ／フラスコ／チューブ）を選ぶだけで子の培養ができ、継代間隔から計算した **次回継代予定をずらせない予定として自動登録** します。保存・廃棄の状態管理、継代間隔の変更、系統の終了にも対応。 |

## 技術構成

- **Flutter**（iOS / Android 共通。動作確認用に Web 版もビルド可）
  - Flutter 3.50 / Dart 3.14。Material は `material_ui` パッケージを使用
- 状態管理：Riverpod 3
- バックエンド：**Firebase**
  - Authentication：Appleでサインイン / Google / メール+パスワード
  - Cloud Firestore：`users/{uid}/...` に保存。オフラインでも書き込みでき、復帰時に同期
  - Cloud Functions（`functions/`、TypeScript）：AIアシスタントと有料プランの確認のサーバー。Claude API・RevenueCat の鍵はここにだけ置く
- 有料プラン（ミニ・ライト）：iPhone は App Store（RevenueCat で管理）、Web は Stripe（準備中。[docs/web-billing-setup.md](docs/web-billing-setup.md)）。同じアカウントで二重に買えないようにしている
- Firebase が未設定の場合は、端末内だけで動く **デモモード**（サンプルデータ入り）で起動します（AIアシスタントは AI を呼ばない簡単な動きになり、購入もその場で切り替わります）

```
lib/
  main.dart / app.dart            起動、Firebase初期化、サインイン判定
  core/                           テーマ（固定=赤枠など）、時刻ユーティリティ、取り消し
  data/                           モデル、ChangeSet（取り消し用の逆差分）、リポジトリ（Firestore / メモリ）
  features/
    scheduler/shift_engine.dart   一括ずらし・空き時間探索（純粋なDart。テストあり）
    calendar/                     タイムライン、ずらしバー、予定編集、週ビュー
    todo/                         タスク一覧、ToDo編集、配置
    auth/                         サインイン
    addons/                       アドオン基盤、予定の自動調整、Googleカレンダー連携、予定パック、継代培養管理、AIアシスタント
test/                             単体テスト・ウィジェットテスト
assets/addon_previews/            アドオン一覧のプレビュー画像
assets/app_icons/                 着せかえのアプリアイコンの見本（iPhone 用の画像は ios/Runner/Assets.xcassets/AppIcon*.appiconset）
tool/preview_main.dart            プレビュー画像を撮るための起動ファイル（Googleカレンダー接続済み・ライト加入済みのデモ）
functions/                        AIアシスタントのサーバー（Cloud Functions。`npm test` でテスト）
store/public/                     アドオンストア（Webサイト。Firebase Hosting。予定パックは packs/、着せかえは themes/）
firestore.rules                   セキュリティルール（本人のデータのみ読み書き可。AI の利用量・プランはサーバーだけが書く。アドオンの要望は送るだけ）
```

### 新しいアドオンを追加するには
1. `lib/features/addons/<名前>/` に `CalendarAddon` を継承したクラスを作る
   （`buildHome` に専用画面、`quickActions` にタイムラインの「＋」メニューの項目、`defaultEnabled` で最初から有効にするか）。
   アドオン固有の設定は `CalendarRepository.setAddonConfig` で保存し、`addonConfigProvider` で読めます。
2. `lib/features/addons/addon_registry.dart` の `addonRegistry` に追加する。
3. アドオン一覧に出すプレビュー画像を `assets/addon_previews/<アドオンID>_<番号>.webp` に置き、`previews` に説明と一緒に書く
   （`flutter build web -t tool/preview_main.dart --no-web-resources-cdn` で起動して撮り、使うところだけを切り抜く）。
4. アドオンストアの `store/public/catalog.json` にも同じ紹介を足す（[docs/addon-store.md](docs/addon-store.md)）。
5. 複数の予定をまとめて作る場合は `expandTemplate`（`features/scheduler/template_expander.dart`）を使い、
   `groupId` を付けると「まとめて移動・削除」が使えます。

## 開発

```bash
flutter pub get
```

```bash
flutter test
```

```bash
flutter analyze
```

### デモモードで動かす（Firebase 不要）

```bash
flutter run --dart-define=DEMO=true
```

時刻を固定したい場合（スクリーンショット用）：

```bash
flutter run -d chrome --dart-define=DEMO=true --dart-define=DEMO_NOW=2026-12-01T10:40:00
```

## Firebase のセットアップ

1. [Firebase コンソール](https://console.firebase.google.com/) でプロジェクトを作成する。
2. **Authentication** で「Apple」「Google」「メール/パスワード」を有効にする。
3. **Cloud Firestore** を作成し、このリポジトリの `firestore.rules` をデプロイする。

   ```bash
   firebase deploy --only firestore:rules
   ```

4. FlutterFire CLI でアプリを登録する（iOS の Bundle ID・Android のアプリIDはどちらも `com.iwatchsan.neocalendar`）。

   ```bash
   dart pub global activate flutterfire_cli
   ```

   ```bash
   flutterfire configure --platforms=ios,android
   ```

   - `ios/Runner/GoogleService-Info.plist` と `android/app/google-services.json` が作られます。
     **これらはコミットしません**（`.gitignore` 済み）。
   - アプリはこれらのファイルから Firebase を初期化します。ファイルが無いとデモモードで起動します。
   - iOS では `GoogleService-Info.plist` が Xcode の Runner ターゲットに含まれていることを確認してください。

### アドオンの要望を読む
アプリの「アドオン」→「他のアドオンを探す」から送られた要望は、Firestore の **`addonRequests`** に保存されます。
[Firebase コンソール](https://console.firebase.google.com/) → Firestore Database → `addonRequests` で読めます
（`title`：ほしいアドオン、`scenes`：使う場面、`detail`：詳しく、`createdAt`：送った日時）。

- 利用者は送るだけで、ほかの人の要望を読むことも、送ったものを直すこともできません（`firestore.rules`）。
  ルールを変えたので、`firebase deploy --only firestore:rules` でデプロイし直してください。
- アカウントが削除されると、その人の要望も Cloud Functions（`aiCleanupOnDelete`）が消します。

## iPhone 版のビルド（Mac が必要）

1. Xcode と CocoaPods をインストールする。
2. `ios/Runner.xcworkspace` を Xcode で開き、Signing & Capabilities で Team を選ぶ。
3. **Appleでサインイン**：Apple Developer Program への登録が必要です。
   `ios/Runner/Runner.entitlements` に Capability を設定済みです。
   Apple Developer の Identifier で「Sign In with Apple」を有効にしてください。
4. **Googleでサインイン**：`GoogleService-Info.plist` の `REVERSED_CLIENT_ID` を
   `ios/Runner/Info.plist` の URL Types（`CFBundleURLTypes`）に追加し、
   `CLIENT_ID` を `GIDClientID` キーとして追加してください。
5. 起動する。

   ```bash
   flutter run -d ios
   ```

## App Store への提出
- **Bundle ID**：`com.iwatchsan.neocalendar`（Android のアプリIDも同じ）
- **対応端末**：iPhone のみ（iPad 向けのスクリーンショットは不要）
- **アイコン**：`assets/icon/app_icon.png`。変えたら次のコマンドで各サイズを作り直します。

  ```bash
  dart run flutter_launcher_icons
  ```

- **App Store の表示名**：`ラボカレ - 研究室のスケジュール`。サブタイトル・説明文・キーワードは [docs/appstore/listing.md](docs/appstore/listing.md)
- **提出用スクリーンショット**：6.9インチ（1320×2868）は `docs/appstore/`、6.3インチ（1206×2622）は `docs/appstore/6.3inch/`
- **プライバシーポリシー**：`docs/privacy-policy.md`。ストアサイトのデプロイ（`firebase deploy --only hosting`）で `https://<プロジェクトID>.web.app/privacy.html` に公開されます。連絡先を書き足してからデプロイし、その URL を App Store Connect に入力
- **アカウント削除**：設定 → アカウントを削除。本人確認をやり直したうえで、クラウドのデータと認証アカウントを消します（Appleでサインインの場合はトークンも取り消し）
- **暗号化の申告**：`Info.plist` に `ITSAppUsesNonExemptEncryption = false` を設定済み

## Mac なしで iOS 版をビルドする（Codemagic）
クラウドの Mac でビルドし、TestFlight へアップロードします。設定は `codemagic.yaml`、準備の手順は [docs/codemagic-setup.md](docs/codemagic-setup.md) にあります。
iOS の Firebase 設定は `GoogleService-Info.plist` をリポジトリに置かず、Codemagic の環境変数から `--dart-define` で渡します（`lib/core/env.dart`）。

## Web 版
同じコードをブラウザ向けにビルドし、Firebase Hosting（まずは `labcale.web.app`、のちに `labcale.com`）に公開します。
データは iPhone 版と同じなので、PC のブラウザでも同じ予定を見て編集できます。
- 有料プランは、iPhone と Web のどちらで加入しても、両方で使えます（Web での申し込みは準備中）
- Googleカレンダー連携も使えます（Google の確認が切れたら、画面の上の「Googleと同期する」を押す）
- 予定の通知は準備中（ブラウザを閉じていても届く）。ホーム画面のアイコン変更は iPhone アプリだけ
- PC の広い画面では、中央に程よい幅で表示します

ビルドと公開は Codemagic のワークフロー **Web → Firebase Hosting**（`codemagic.yaml`、設定は `firebase.web.json`）で行います。
準備の手順は [docs/web-setup.md](docs/web-setup.md) にあります。

## Android
Android の人には、Google Play のアプリではなく、Web 版を「ホーム画面に追加」して使ってもらいます（PWA。[docs/android-setup.md](docs/android-setup.md)）。

次のアプリ版のビルドは、今は使っていません（コードと設定は残しています）。Codemagic のワークフロー **Android → AAB** で、Google Play に出す AAB を作ります（Mac も Android Studio もいりません）。
- Firebase の設定は、iPhone 版と同じくビルド時に渡します（`FIREBASE_ANDROID_API_KEY`・`FIREBASE_ANDROID_APP_ID`）。`google-services.json` はリポジトリに入れません。
- Googleでサインインは、ウェブ クライアントの ID（`GOOGLE_WEB_CLIENT_ID`）と、署名の SHA-1 の登録で動きます。
- Appleでサインインは、ブラウザで Apple の画面が開きます（iPhone で作ったアカウントにも入れます）。
- 有料プランは Google Play の定期購入（RevenueCat の `REVENUECAT_ANDROID_API_KEY`）。iPhone で入ったプランも同じアカウントなら使えます。
- ホーム画面のアイコンの切り替えは iPhone だけです。

準備から公開までの手順は [docs/android-setup.md](docs/android-setup.md)、ストアに載せる文章と画像は [docs/googleplay/](docs/googleplay/listing.md) にあります。
