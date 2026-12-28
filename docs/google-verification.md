# Google の確認（OAuth アプリの審査）の申請

Googleカレンダー連携は、Google の確認が通るまで「テスト中」のままです。そのあいだの制限は次のとおりです。

- 接続できるのは、テストユーザーに登録した人だけです（App Store の審査担当者も接続できません）。
- 接続が7日ほどで切れ、つなぎ直しが必要になることがあります。

ここでは、Google の確認を申請する手順をまとめます。作業はすべて Google Cloud コンソールで行います（プロジェクト：`neocalendar-b00ab`）。
画面は「Google Auth Platform」（左のメニューの「API とサービス」→「OAuth 同意画面」から開く）です。

> ラボカレが使う3つのスコープ（`calendar.calendarlist.readonly`・`calendar.events.readonly`・`calendar.events`）は、
> Google の区分では「機密性の高いスコープ」（sensitive）です。審査にはデモ動画が必要ですが、外部のセキュリティ診断は要りません。
> 通常は数日〜数週間かかります。途中で Google からメールで質問が来たら、そのメールに返信します。

---

## 1. ブランディング（アプリの情報）

「Google Auth Platform」→「ブランディング」で、次のとおり入れて保存します。

| 項目 | 入れる内容 |
|---|---|
| アプリ名 | `ラボカレ` |
| ユーザー サポートメール | 問い合わせを受けるメールアドレス |
| アプリのロゴ | `docs/google-verification/logo-120.png`（120×120。なくても申請できる） |
| アプリのホームページ | `https://about.labcale.com/`（`web.app` は不可。下の「ホームページの移動」） |
| プライバシー ポリシー | `https://about.labcale.com/privacy.html` |
| 利用規約 | 空欄でよい |
| 承認済みドメイン | `labcale.com`・`neocalendar-b00ab.web.app`・`labcale.web.app`（Web 版）・`neocalendar-b00ab.firebaseapp.com`（すでにあればそのまま） |
| デベロッパーの連絡先 | Google から連絡を受けるメールアドレス |

## 2. 対象（公開ステータス）

「Google Auth Platform」→「対象」で、次の2つを確かめます。

- ユーザーの種類が「外部」になっていること。
- 公開ステータスの **「アプリを公開」** を押して、「本番環境」にすること。

本番環境にすると、確認が通るまでのあいだ、次のようになります。

- 接続するときに「Google はこのアプリを確認していません」という警告が出ます。「詳細」→「ラボカレ（安全ではないページ）に移動」で進めます。
- テストユーザー以外の人も接続できます（確認が通るまでは100人まで）。App Store の審査担当者も接続できるようになります。
- 7日で接続が切れる制限がなくなります。

## 3. データアクセス（スコープの説明）

「Google Auth Platform」→「データアクセス」に、次の3つのスコープが入っていることを確かめます（`docs/google-calendar-setup.md` で追加済みのはず）。

- `.../auth/calendar.calendarlist.readonly`
- `.../auth/calendar.events.readonly`
- `.../auth/calendar.events`

申請の画面では、スコープごとに「どう使うか」を書きます。審査担当者は英語で読むので、下の英文をそのまま貼ってください。

**calendar.calendarlist.readonly**

```
LabCale (ラボカレ) is a schedule app for university lab members. In the optional "Google Calendar" add-on, the user chooses which of their own Google calendars to show in the app. We read the calendar list only to show the calendar names in this picker and to know which calendars the user can write to. The list is not used for any other purpose.
```

**calendar.events.readonly**

```
Used in "View only" mode, which is the default. After the user selects calendars, the app reads the events in those calendars (from one week ago to two months ahead) and shows them in the app's day, week and month views, so the user can plan lab work around existing commitments. In this mode the app never writes to Google Calendar, so we request read-only access instead of full access.
```

**calendar.events**

```
Requested only when the user explicitly switches the add-on to "Edit" mode (incremental authorization). In this mode, when the user moves, renames or deletes an imported event in the app, the same change is written back to Google Calendar, and events that the user created in the app (only the kinds the user chose) are added to the calendar the user selected. We need write access to events for this two-way sync. We do not need calendar settings or sharing (ACL) access, so we use calendar.events instead of the full calendar scope.
```

**データの扱い（説明欄があれば、あわせて貼る）**

```
Imported events are stored only in the user's own account data (Firebase) so that they can be shown on the user's devices, and they are deleted when the user disconnects the add-on. Google user data is never sold, used for advertising, or used to train AI/ML models. When the optional AI assistant is used, the titles and descriptions of events imported from Google Calendar are never sent to the AI; only the busy time ranges are used to find free time. Our privacy policy (https://neocalendar-b00ab.web.app/privacy.html, section 4) states that our use of Google user data complies with the Google API Services User Data Policy, including the Limited Use requirements.
```

## 4. デモ動画（YouTube の限定公開）

**パソコンの Web 版（https://labcale.web.app）で撮ります。** Google は、同意画面のアドレスバーにアプリのクライアント ID が見えることを求めているためです（iPhone では見えません）。
Windows の「Snipping Tool」の録画で、ブラウザ全体（同意の小さな窓とそのアドレスバーも）を撮ります。1〜3分程度でかまいません。

撮る前に、ラボカレで「接続を解除」し、https://myaccount.google.com/connections でラボカレのアクセス権も消しておきます（消さないと、同意画面が出ずに閉じることがあります）。

1. ブラウザで labcale.web.app を開く（アプリ名が分かるように）。
2. 「アドオン」→「Googleカレンダー連携」→「開く」。使い方で **「見るだけ」** を選び、Google に接続する。
3. Google のアカウントを選び、**同意画面（アプリ名「ラボカレ」・許可する内容の一覧・アドレスバーの `client_id=…`）を3秒ほど止めて映す**。そのあと許可する。
4. 取り込むカレンダーを選ぶ（ここが `calendarlist.readonly` の使い道）。
5. ホームやカレンダーに Google の予定が出るところを映す（`events.readonly`）。
6. 使い方を **「編集する」** に変え、もう一度出る同意画面を映して許可する。
7. 取り込んだ予定の時間をアプリで変え、Google カレンダー（アプリか calendar.google.com）でも変わったことを映す（`calendar.events`）。
8. 「接続を解除」を押す。

撮った動画は YouTube に **「限定公開」** でアップロードし、その URL を申請の画面に入れます。
画面が日本語なので、YouTube の説明欄に次の英文を貼っておくと伝わりやすくなります。

```
Demo of LabCale (ラボカレ) for Google OAuth verification. The app UI is in Japanese.
0:00 Open the app → Add-ons → "Google Calendar" add-on.
Choose "View only" (見るだけ) and connect: the OAuth consent screen shows the app name and the requested scopes.
Pick calendars to import (calendar.calendarlist.readonly).
Imported events are shown in the app's home and calendar views (calendar.events.readonly).
Switch to "Edit" (編集する): a second consent screen asks for calendar.events.
Moving an imported event in the app updates the same event in Google Calendar (calendar.events).
Finally, "Disconnect" (接続を解除) removes the imported events from the app.
```

（動画の時間に合わせて、各行の頭に `0:15` のような時刻を足すと、なおよいです。）

## 5. 申請する

「Google Auth Platform」→「確認センター」（Verification Center）を開き、「確認のために送信」を押します。
質問に答え、デモ動画の URL とスコープの説明（3）を入れて送信します。

「スコープの理由」の欄が1つだけのとき（1000文字まで）：

```
LabCale is a schedule app for university lab members. All scopes are used only by its optional Google Calendar add-on.
calendar.calendarlist.readonly: shows the names of the user's calendars so the user can choose which ones to import.
calendar.events.readonly: used in "View only" mode. The app reads events in the selected calendars and shows them in its day, week and month views. It never writes to Google Calendar in this mode.
calendar.events: requested only when the user chooses "Edit" mode. Changes the user makes to imported events in the app (move, rename, delete) are written back to Google Calendar, and events created in the app (only the kinds the user chose) are added to the calendar the user selected. Read-only access cannot do this, and we do not need calendar settings or sharing access, so we do not request the full calendar scope.
```

「詳細」の欄（1000文字まで）：

```
LabCale is available on the web (https://labcale.web.app); the iPhone app is under App Store review. The app UI is in Japanese; the demo video description explains each step in English.
The Google Calendar add-on is part of a paid plan. If you need a test account, please contact us and we will provide one.
Imported events are stored only in the user's own account data (Firebase) and are deleted when the user disconnects the add-on. Google user data is never sold, used for advertising, or used to train AI models. Titles and descriptions of events imported from Google Calendar are never sent to the AI assistant; only busy time ranges are used to find free time.
Privacy policy (English, section 4): https://about.labcale.com/privacy.html#en
```

（以前に使った文。12月末に `web.app` のホームページは認められないと回答が来たので、もう使いません）「再審査請求の理由」（所有権を確認済みなのに「ホームページのウェブサイトが登録されていません」と出るとき）：

```
I am the verified owner of https://neocalendar-b00ab.web.app/ in Google Search Console (URL-prefix property, HTML tag). The same Google account is an Owner of the Google Cloud project neocalendar-b00ab. More than 24 hours have passed since the verification, but the homepage is still reported as not registered to me. Please review it again.
```

- **ドメインの所有確認を求められたら**：[Search Console](https://search.google.com/search-console) で `https://neocalendar-b00ab.web.app/` を「URL プレフィックス」で追加し、確認方法に「HTML タグ」を選びます。
  表示される `<meta name="google-site-verification" content="……">` の **content の値** を教えてください。ストアサイトと Web 版に入れて公開します（秘密の値ではありません）。
  `labcale.web.app` も同じように求められたら、その値も教えてください。
- 送信したあとは、Google からのメール（デベロッパーの連絡先あて）を確認し、質問が来たら返信します。
- **「プライバシー ポリシー ページに十分なコンテンツがありません」と言われたら**：審査は英語で行われるため、
  `privacy.html` には日本語版のあとに英語版（`privacy.html#en`）があります。英語版の「4. Google user data」に、
  使うスコープ・使い方・保存・共有・削除と、「限定使用（Limited Use）」の一文を書いています。
  トップページの下にも、JavaScript なしで読めるアプリの説明とポリシーへのリンクがあります。
  直したら `npx firebase-tools deploy --only hosting` で公開し、ブランディングの画面で「問題は修正した」→「続行」を押します。

## 6. 確認が通ったら

- 「確認されていません」の警告が出なくなり、だれでも接続できるようになります。
- App Store の審査メモの「Google連携は Google の審査中」の一文は消してかまいません。

## 7. ホームページの移動（about.labcale.com）

12月末に、Google から「ホームページとプライバシーポリシーは、自分が所有し確認済みのドメインに置くこと」とメールが来ました。
`web.app` は Google のドメインなので、ストアサイト（`neocalendar-b00ab`）を `about.labcale.com` でも開けるようにします。
`labcale.com` そのものは旧ラボカレが使っているので、1/31 まで変えません。

1. Firebase コンソール → Hosting → サイト **`neocalendar-b00ab`** → カスタムドメインを追加 → `about.labcale.com`（リダイレクトは設定しない）。
2. 表示されたレコードを、Vercel の labcale.com の DNS Records に **追加** する（Name は `about`）。今あるレコードは消さない・変えない。
3. Firebase で「確認」を押し、`https://about.labcale.com/` と `/privacy.html` が開けるまで待つ（最大24時間）。
4. Google Cloud のブランディングで、ホームページとプライバシーポリシーの URL を変え、承認済みドメインに `labcale.com` を足して保存する（今あるドメインは消さない）。
5. 確認センターから送信し直す。
6. Google からのメールに **返信** する（返信しないと審査が進まない）。

```
Hello,

Thank you for reviewing our app. We have addressed the issue.

Our homepage and privacy policy are now hosted on labcale.com, a domain that we own and have verified in Google Search Console (Domain property):

- Homepage: https://about.labcale.com/
- Privacy policy: https://about.labcale.com/privacy.html (English version: https://about.labcale.com/privacy.html#en)

We have updated these URLs in the Google Cloud Console for project neocalendar-b00ab and resubmitted the app for verification.

Please continue the verification process. Thank you.
```
