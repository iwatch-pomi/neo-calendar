# 審査の「Guideline 2.1 - Information Needed」への返信

App Store の審査で、次の2つを求められたときの対応です。

- 実機での画面収録
- アプリについての7つの質問への答え

アプリのコードに問題があったわけではありません。足りなかったのは情報です。

## やること（この順番で）

1. **審査用のアカウントを作る**（手順A）
2. **iPhone で画面を収録する**（手順B）
3. **App Store Connect の「App Review に関する情報」を埋める**（手順C）
   - サインイン情報
   - メモ欄に、下の英文を貼る
4. **審査への返信を送る**（手順D）
   - 英文を貼り、画面収録の動画を添付する

---

## 手順A：審査用のアカウントを作る

審査の担当者がサインインするためのアカウントを用意します。

1. TestFlight のラボカレで、**新規登録** を開く。
2. 審査専用のメールアドレスとパスワードで、アカウントを作る。
   - メールアドレスは、受信できるものなら何でもよいです（Gmail のエイリアス `あなたのアドレス+review@gmail.com` でも可）。
   - パスワードは、ほかで使っていない新しいものにしてください。
3. 例として、予定・ToDo を2〜3件入れておく。担当者が開いたときに、使い方が分かりやすくなります。
4. メールアドレスとパスワードは、**App Store Connect の画面にだけ** 入れる（手順C）。
   - このチャットや GitHub には書かないでください。

注意：

- このアカウントは、**審査が終わるまで削除しないでください**。
- 画面収録の中で「アカウントの削除」を見せるときは、**別の使い捨てアカウント**を使ってください（手順B の 6）。

## 手順B：画面収録（iPhone、最新の iOS）

### 準備

- iPhone の iOS を最新にする（求められています）。
- **審査に出したビルドと同じビルド番号**を TestFlight で入れる。
  - TestFlight のアプリ内課金は、テスト用の購入です。お金はかかりません。
- コントロールセンターに「画面収録」を追加する：設定 → コントロールセンター。
- 通知を切っておく（集中モード → おやすみモード）。個人の通知が映らないようにするためです。
- 収録用に、もう1つ使い捨てのメールアドレスを用意する（新規登録と削除を見せるため）。

### 収録の順番（3〜5分くらい）

コントロールセンターから収録を始めます。**ホーム画面で、ラボカレのアイコンをタップするところから**撮ってください。

1. **起動・新規登録**
   - アイコンをタップ → サインイン画面 →「新規登録」→ 使い捨てのメールアドレスで「アカウントを作成」。
2. **基本の機能（無料）**
   - ＋ →「新しい予定」で「ずらせない」予定を1つ入れる（例：ゼミ）。
   - 続けて「ずらせる」予定を1つ入れる（例：論文読み）。
   - 「遅れた？ まとめて後ろへ」（+15分）を押す。ずらせる予定だけ後ろに動くことを見せる。
   - タスク画面で ToDo を追加 → ホームの「空きに入れる」で空き時間に入るところを見せる。
   - 1日／1ヶ月の表示の切り替え、カレンダー画面を少し見せる。
3. **アドオン（無料）**
   - アドオン画面 →「複数予定の一括登録」か「微生物実験の培養管理」をオンにして、少し使う。
4. **有料プラン**
   - アドオン →「AIアシスタント」をオン → プランの画面が開く → ライト（480円）を購入（テスト購入）。
   - AI タブで「明日の10時から資料作成2時間」と送る →「同意して使う」→ 予定が入るところを見せる。
   - アドオン →「Googleカレンダー連携」→「開く」→ Google に接続 → Google の予定がホームに出るところを見せる。
   - 「購入を復元」ボタンがあることも映す。
5. **サインアウトとサインイン**
   - 設定 →「サインアウト」→ もう一度メールアドレスでサインイン。
6. **アカウントの削除**
   - 設定 →「アカウントを削除」→ 確認 → もう一度サインインの確認 →「アカウントを削除しました」→ サインイン画面に戻るところまで。
   - ここは **手順1で作った使い捨てのアカウント**で行う。審査用のアカウントは消さない。

収録を止めたら、写真アプリで最初と最後の余分な部分を切り取ります。

### 気をつけること

- Google の接続画面などに、**自分の本名やメールアドレスが映る**ことがあります。
  - 気になる場合は、収録用の Google アカウントを使ってください。
  - 映っても審査の担当者にしか見えませんが、念のため。
- Google の画面に「このアプリは Google で確認されていません」と出ることがあります。
  - Google の確認（審査）が済んでいないためです。「詳細」→「ラボカレ（安全ではないページ）に移動」で進めます。
  - Google の確認が済むまでは、メモ欄にこのことを書いておきます（下の英文に入れてあります）。
- Google Cloud の OAuth 同意画面の「公開ステータス」が「テスト」のままだと、テストユーザー以外は接続できません。
  - 審査の担当者が Google 連携を試せるように、**「本番環境」**にしておいてください。
  - Google の確認を申請しているなら、すでに本番環境のはずです。

## 手順C：App Store Connect の「App Review に関する情報」

App Store Connect → アプリ → iOS App 1.0 → 下の方の **「App Review に関する情報」**。

- **サインインが必要です**：チェックを入れる
  - ユーザー名：手順A のメールアドレス
  - パスワード：手順A のパスワード
- **連絡先情報**：名前・電話番号・メールアドレス（担当者が連絡するためのもので、公開されません）
- **メモ**：下の英文を貼る（4000文字まで。下の英文は収まります）

保存します。

## 手順D：審査への返信

App Store Connect → アプリ → **App Review**（メールのリンク「App Review page」）→ メッセージに返信。

- 下の英文を貼る。
- 手順B の動画を添付して送る。
  - 動画が大きくて添付できないときは、写真アプリで短く切るか、解像度を下げて書き出してください。

返信を送ると、審査が再開されます。ビルドを作り直したり、もう一度提出したりする必要はありません。

---

## 返信とメモ欄に貼る英文

`[ ]` の中だけ、実際の内容に合わせて直してください。
ログイン情報はこの文には入れません。App Store Connect の「サインイン情報」の欄に入れます。

```
Thank you for reviewing LabCale (ラボカレ). Please find the requested information below. A screen recording captured on a physical iPhone running the latest iOS is attached.

1. Screen recording
The attached video starts by launching the app and shows: account registration (email), the main scheduling features, add-ons, purchasing the "Lite" subscription and using the paid features (AI assistant and Google Calendar integration), sign-out and sign-in, and account deletion (Settings > アカウントを削除 / Delete account).
The app has no user-generated content shared with other users: every user's events, to-dos and settings are private to their own account and are never shown to anyone else, so reporting and blocking features are not applicable.

2. Purpose and target audience
LabCale is a daily scheduling app for university students and researchers who work in laboratories. Experiments often run long, while seminars, classes and timed lab work cannot move. LabCale plans the day in 15-minute steps, separating fixed events (ずらせない) from flexible ones (ずらせる). When something runs late, one tap pushes only the flexible events back, and to-dos can be placed into free time automatically. Anyone can sign up and use it; it is not limited to a specific university or organization.

3. How to access the main features
- Sign in with the demo account in the Sign-In Information section, or create a new account with "新規登録" (Sign up). Sign in with Apple and Google are also available.
- Home tab (ホーム): add an event with the + button (新しい予定). Choose "ずらせない" (fixed) or "ずらせる" (flexible). The "遅れた？ まとめて後ろへ" button pushes flexible events back by 15 minutes.
- Tasks tab: add to-dos, then tap "空きに入れる" (Place into free time) on the Home tab.
- Add-ons tab (アドオン): free add-ons such as batch event registration (複数予定の一括登録), routine/timetable (ルーティン), culture management (微生物実験の培養管理) and themes (着せかえ) can be turned on with the switch.
- Paid features: in Add-ons, turn on "AIアシスタント" (AI assistant). The plan screen opens; purchase "ライト" (Lite) with a Sandbox account. Then open the AI tab and send e.g. 「明日の10時から資料作成2時間」 ("2 hours of writing from 10:00 tomorrow"). On first use, a consent dialog explains what is sent to the AI; tap "同意して使う" (Agree). The event is then added to the calendar. For Google Calendar, turn on "Googleカレンダー連携" and tap "開く" (Open) to connect a Google account. [Google's verification of our OAuth consent screen is in progress, so Google may show an "unverified app" screen; tap "Advanced" and continue.]
- Settings tab (設定): sign out (サインアウト) and delete account (アカウントを削除). Account deletion removes the account and all of its data from our servers.

4. External services
- Firebase (Google): Authentication, Cloud Firestore (data storage), Cloud Functions (server for the AI assistant and subscription checks)
- Sign in with Apple, Google Sign-In
- Google Calendar API (only when the user connects Google Calendar; called from the device, and imported events are saved in the user's private account data)
- Anthropic Claude API (AI assistant, called from our server only after the user agrees)
- Apple In-App Purchase, with RevenueCat for subscription status

5. Regional differences
The app functions the same in all regions where it is available. The user interface is in Japanese.

6. Regulated industries / third-party material
Not applicable. LabCale is a personal scheduling tool with no regulated services or protected third-party content.

7. In-App Purchases
Two auto-renewable monthly subscriptions, submitted together with this version:
- ミニ / Mini (neocalendar_mini_monthly, ¥150/month): Google Calendar integration
- ライト / Lite (neocalendar_ai_plus_monthly, ¥480/month): Google Calendar integration + AI assistant
All other features are free. Purchases can be restored with "購入を復元" (Restore purchases) on the plan screen.
```

### 英文の中で、状況に合わせて直すところ

- `[Google's verification ... continue.]`
  - Google の確認が**済んだら**、この1文を消してください。
  - まだなら、`[ ]` の記号だけ消して残してください。
- 配信地域を日本だけにしている場合は、5. を次に替えてもよいです。
  `The app is currently distributed in Japan only, and it functions the same throughout that region. The user interface is in Japanese.`

---

# 「Guideline 2.3.10 - Accurate Metadata」への返信（12/30）

「アプリに Android の話が入っているので消してほしい」という指摘です（1.0.1 のビルド5）。
iPhone アプリの普段の画面に Android は出ませんが、アプリから開くページ（アドオンストア・プライバシーポリシー）に「Android 版」「Google Play」と書いてありました。
ページとアプリの両方から消しました（`test/android_test.dart` で、また入らないように確かめています）。

順番：

1. PowerShell で `npx firebase-tools deploy --only functions,hosting`（ページを直す。先にやる）
2. Codemagic の iOS のビルド（バージョン 1.0.1）
3. App Store Connect で、新しいビルドに差し替えて保存
4. 審査のメッセージに下の英文を返信し、審査に再提出

```
Hello,

Thank you for your review. We have removed all Android references.

- App: we removed the wording that mentioned Android and Google Play from the app, and uploaded a new build.
- Web pages opened from the app (add-on store, privacy policy and terms): we removed all references to Android and Google Play.

The new build is attached to version 1.0.1. Please continue the review. Thank you.
```
