# NeoCalendar

**予定が崩れても、計画を立て直せる。**

予定に入っていないToDoは溜まるだけで、いつまでも消化されない。
NeoCalendar は ToDo をカレンダー上の「時間」に置くことで、確実に消化できるようにするカレンダーアプリです。
iPhone 版を先行して開発し、同じコード（Flutter）で Android 版も出します。

| ホーム | +15分 で自動調整 | タスク | カレンダー（月） | カレンダー（週） |
|---|---|---|---|---|
| ![](docs/screenshots/01_home.png) | ![](docs/screenshots/02_shift.png) | ![](docs/screenshots/03_tasks.png) | ![](docs/screenshots/04_calendar_month.png) | ![](docs/screenshots/05_calendar_week.png) |

| アドオン一覧 | 複数予定の一括登録 | 微生物実験の培養管理 | 設定 |
|---|---|---|---|
| ![](docs/screenshots/06_addons.png) | ![](docs/screenshots/07_plan_pack.png) | ![](docs/screenshots/08_culture.png) | ![](docs/screenshots/09_settings.png) |

## 特徴

### 1. 「ずらせない予定」と「ずらせる予定」
- **ずらせない予定**（会議・授業・培養の作業など）は **薄めの赤** の塗り＋「（固定）」と鍵で表示。
- **ずらせる予定**（メール返信・レポート作成・実験の実行など）は **薄めの水色** の塗りで表示。
- 色が付くのはこの2種類の予定だけで、それ以外は **ごく薄いグレーの背景に白いカード**、左寄せの大きな見出し、選択中だけ黒いピル、という余白と文字で見せるシンプルなデザインです。
- 想定より時間がかかったら、画面下の **ずらしバー（+5分 / +15分 / +30分 / 指定）** を押すだけで、
  今以降のずらせる予定が **まとめて後ろへ** ずれます。
  - 今やっている作業は終了時刻が延びます。
  - ずらせない予定にぶつかる予定は、その **後ろの空き時間へ自動で回り込みます**。
  - その日に収まらない予定は「明日へ回す」「タスクに戻す」「そのまま」から選べます。
  - すべての操作は「元に戻す」で取り消せます。

### 2. タスク（ToDo）は予定へ
- ToDo は「かかりそうな時間」と一緒に登録します。
- 未配置の件数と合計時間を常に表示し、「予定にしないと溜まるだけ」を見える化します。
- 「すべて / 今日 / 未配置 / 完了」で絞り込み。予定に入ったタスクには「今日 14:00」のように配置先が出ます。
- **今日へ**：今以降の最初の空き時間に入れる。
- **クイック追加**：実験タスク・レポート作成・メール対応をよく使う所要時間つきで追加。
- **空き時間にまとめて入れる**：今日の空き時間（9:00〜20:00）に、期限・優先度順で一括配置する。

### 3. 画面構成
下部タブは **ホーム**（週の帯＋1日のタイムライン）／**タスク**／**カレンダー**（月・週）／**アドオン**／**設定**（アカウント、週の開始曜日）。ライトテーマのみです。

### 4. アドオン（カレンダーを自分向けにカスタム）
アドオン一覧から必要な機能だけをオンにできます。現在は組み込みのアドオンのみです。

| アドオン | 内容 |
|---|---|
| **複数予定の一括登録**（予定パック） | 「実験の日」「出張準備」など、複数の予定を相対時刻のテンプレートとして保存し、ボタン一つで **1つ1つ分かれた予定として** 一括登録します。登録した予定はグループとしてまとめて移動・削除できます。 |
| **微生物実験の培養管理** | 菌種とプロトコル（大腸菌の前培養→本培養、3日ごとの継代、酵母バッチ培養、コロニー観察）を選んで培養を開始すると、植え継ぎ・観察・回収の時刻を **ずらせない予定** として自動登録します。進行中の培養と「次の作業」を一覧できます。 |

## 技術構成

- **Flutter**（iOS / Android 共通。動作確認用に Web 版もビルド可）
  - Flutter 3.50 / Dart 3.14。Material は `material_ui` パッケージを使用
- 状態管理：Riverpod 3
- バックエンド：**Firebase**
  - Authentication：Appleでサインイン / Google / メール+パスワード
  - Cloud Firestore：`users/{uid}/...` に保存。オフラインでも書き込みでき、復帰時に同期
- Firebase が未設定の場合は、端末内だけで動く **デモモード**（サンプルデータ入り）で起動します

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
    addons/                       アドオン基盤、予定パック、微生物培養管理
test/                             単体テスト・ウィジェットテスト
firestore.rules                   セキュリティルール（本人のデータのみ読み書き可）
```

### 新しいアドオンを追加するには
1. `lib/features/addons/<名前>/` に `CalendarAddon` を継承したクラスを作る
   （`buildHome` に専用画面、`quickActions` にタイムラインの「＋」メニューの項目）。
2. `lib/features/addons/addon_registry.dart` の `addonRegistry` に追加する。
3. 複数の予定をまとめて作る場合は `expandTemplate`（`features/scheduler/template_expander.dart`）を使い、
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

4. FlutterFire CLI でアプリを登録する（iOS の Bundle ID は `com.neocalendar.neoCalendar`、Android は `com.neocalendar.neo_calendar`）。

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

## Android 版（今後）
同じコードのまま動きます。追加で必要なのは次のとおりです。
- `google-services.json` の配置（`flutterfire configure` で自動）
- Google サインイン用に、デバッグ／リリース鍵の SHA-1 を Firebase に登録
- Android での Appleサインイン（Web フロー）の設定
