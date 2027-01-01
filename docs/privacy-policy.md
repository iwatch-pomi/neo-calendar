# ラボカレ プライバシーポリシー

最終更新日：2027年1月1日

ラボカレ（以下「本アプリ」。スマホのアプリと Web 版があります）は、利用者の個人情報を次のとおり取り扱います。

English version: [Privacy Policy (English)](#en)

## 1. 取得する情報

| 情報 | 取得のタイミング |
|---|---|
| メールアドレス | メールアドレスでの登録、Appleでサインイン、Googleでサインインのとき |
| 名前（表示名） | Appleでサインイン、Googleでサインインのときに、各サービスから提供される場合 |
| ユーザーID | サインインのときに認証サービスが発行する識別子 |
| 予定・タスク・予定パック・培養の記録・アドオンの設定（着せかえの選択を含む） | 利用者が本アプリに入力したとき |
| Googleカレンダーの予定（タイトル・日時・説明。終日の予定を含む）、カレンダーの一覧（名前・ID・書き込めるか）、接続した Google アカウントのメールアドレス | アドオン「Googleカレンダー連携」で利用者が接続し、取り込むカレンダーを選んだとき |
| AIへの依頼の文、AIの返事（チャット履歴）、AIのおすすめ、AIへのカスタム指示 | アドオン「AIアシスタント」を利用したとき |
| アドオンの要望（ほしいアドオンの文、使う場面、端末の種類）と、送った人のユーザーID | 「他のアドオンを探す」から要望を送ったとき |
| AIの利用量（費用の集計）、有料プランの契約状態（プランの種類・有効期限・契約した場所・更新の状態） | アドオン「AIアシスタント」「Googleカレンダー連携」を利用したとき、有料プランを購入・更新・解約したとき |

予定の通知は、スマホのアプリでは端末の中だけで予約します（通知の設定と予約の内容を外部に送ることはありません）。Web 版で通知をオンにしたときだけ、サーバーから通知を送るために、ブラウザが発行する通知の宛先、通知の設定、タイムゾーン、これから通知する時刻をサーバーに保存します。通知をオフにするかサインアウトすると、その端末には送られなくなります。

本アプリは、位置情報、連絡先、写真、端末内の他のカレンダーには一切アクセスしません。広告やトラッキングのための情報も取得しません。
有料プランの支払いは、スマホのアプリではアプリを入手したストア（App Store など）、Web 版では決済会社 Stripe の画面で行われ、本アプリはクレジットカードの番号などの支払い情報を受け取りません。

## 2. 利用目的

- 利用者を識別し、サインインできるようにするため
- 入力された予定・タスクなどを保存し、利用者の複数の端末で同期するため
- 不具合の調査や、お問い合わせへの対応のため
- Googleカレンダーの予定を本アプリに表示し、利用者が「編集する」を選んだときは、本アプリで行った変更・削除と、本アプリで作った予定（利用者が選んだ種類だけ）を Googleカレンダーに反映するため
- AIアシスタントで、利用者の依頼に応じて予定を組み立て・提案するため（利用量の上限の管理、不正な利用の防止を含む）
- 有料プランの契約状態を確認するため
- Web 版で、利用者が通知をオンにした端末に、予定の通知を送るため
- 送られた要望をもとに、新しいアドオンを検討するため

上記以外の目的には利用しません。

## 3. 保存先と第三者への提供

- 情報は、Google LLC が提供する **Firebase**（Firebase Authentication、Cloud Firestore）に保存されます。Firebase における取り扱いは [Firebase のプライバシーとセキュリティ](https://firebase.google.com/support/privacy) をご覧ください。
- Appleでサインイン、Googleでサインインを利用した場合、サインインの処理のために Apple Inc.、Google LLC と情報をやり取りします。
- AIアシスタントの処理は、Firebase の **Cloud Functions**（東京リージョン）で行います。
- **AIアシスタントを使うとき**（利用者が同意したときだけ）、依頼の文、予定と ToDo のタイトル・日時（AI が読むのに必要な期間だけ）、AIへのカスタム指示、直近の会話を、AI の処理のために **Anthropic, PBC**（米国。AI「Claude」の提供元）に送ります。**送った情報が Anthropic の AI の学習に使われることはありません**（本アプリが使う事業者向けサービス（API）に適用される [Anthropic の商用利用規約（英語）](https://www.anthropic.com/legal/commercial-terms) で定められています。[Anthropic の説明（英語）](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training)）。取り扱いは [Anthropic のプライバシーポリシー](https://www.anthropic.com/legal/privacy) をご覧ください。同意はアプリの「AIアシスタントの設定」でいつでも取り消せます。
- 有料プランの購入・契約状態の管理には **RevenueCat, Inc.**（米国）を使います。RevenueCat には、本アプリのユーザーID と、ストアの購入情報が送られます（メールアドレスや予定は送りません）。取り扱いは [RevenueCat のプライバシーポリシー](https://www.revenuecat.com/privacy) をご覧ください。
- **Web 版で有料プランに申し込むとき**、支払いと契約の管理のために **Stripe**（Stripe, Inc.（米国）とその関連会社）を使います。Stripe には、本アプリのユーザーID、メールアドレス、申し込んだプランが送られます（予定は送りません）。カードの情報は、利用者が Stripe の画面に直接入力します。取り扱いは [Stripe のプライバシーポリシー](https://stripe.com/jp/privacy) をご覧ください。
- **Web 版で通知をオンにしたとき**、予定の通知（予定のタイトルと日時）は、お使いのブラウザの提供元（Google、Apple、Mozilla、Microsoft）の配信サービスを通って届きます。内容は暗号化して送るため、配信サービスは読むことができません。
- アドオンストア（Webサイト）から予定パックや着せかえを追加するとき、本アプリはストアにその名前（ID）だけを送って中身を受け取ります。ユーザーID、メールアドレス、予定は送りません。ストアは Firebase Hosting で公開しています。
- 法令に基づく場合を除き、利用者の同意なく第三者に提供することはありません。
- 情報を販売したり、広告に利用したりすることはありません。

## 4. Google ユーザーデータの取り扱い

本アプリが Google API から受け取った情報の利用と他のアプリへの移転は、[Google API サービスのユーザーデータに関するポリシー](https://developers.google.com/terms/api-services-user-data-policy)（「限定使用」の要件を含む）に従います。

### 4-1. アクセスする Google ユーザーデータ

利用者がアドオン「Googleカレンダー連携」で Google アカウントを接続し、許可したときだけ、次の権限（スコープ）で Google Calendar API にアクセスします。

| 権限（スコープ） | 使う場面 | アクセスする情報 |
|---|---|---|
| `calendar.calendarlist.readonly` | 常に | カレンダーの一覧（名前・ID・書き込めるか）。取り込むカレンダーを利用者が選ぶ画面と、予定を追加するカレンダーを選ぶ画面に表示するため |
| `calendar.events.readonly` | 「見るだけ」を選んだとき | 利用者が選んだカレンダーの予定（タイトル・開始と終了の日時・説明）。過去7日から60日先まで |
| `calendar.events` | 「編集する」を選んだとき | 上と同じ予定の読み取りと、本アプリでの変更・削除・追加の書き込み |

Google アカウントのメールアドレスは、どのアカウントに接続しているかを画面に表示するために使います。

### 4-2. 使い方

- Googleカレンダーの情報は、上記2の目的（予定を本アプリのカレンダーに表示し、空き時間を計算すること、利用者が選んだ範囲での変更・追加の反映）だけに使います。
- 広告、販売、AI・機械学習モデルの学習には使いません。
- AIアシスタントを使うときも、Googleカレンダーから取り込んだ予定の **タイトルや説明は AI に送りません**。予定が入っている時間帯だけを、空き時間を計算するために使います。
- 利用者がアドオンの設定で「編集する」を選んだときだけ、Googleカレンダーに書き込みます。書き込むのは、利用者が本アプリで行った予定の変更・削除と、利用者が「Googleに追加する」と設定した種類の、本アプリで作った予定（タイトル・日時・メモ）だけです。「見るだけ」を選んだときは、読み取りの権限だけを求め、Googleカレンダーには書き込みません。

### 4-3. 保存

- 取り込んだ予定（タイトル・日時・説明）と、接続したアカウントのメールアドレス、選んだカレンダーの ID は、利用者の複数の端末で同じ予定を表示するために、利用者のアカウントのデータとして Cloud Firestore に保存します。通信と保存はどちらも暗号化され、利用者本人だけが読み書きできるようアクセスを制限しています。
- Google のアクセストークンは、端末（スマホのアプリでは Google のサインイン機能、Web 版ではブラウザ）の中だけで扱い、本アプリのサーバーには送りません。本アプリのサーバーが Google API にアクセスすることはありません。

### 4-4. 共有

- Google ユーザーデータを第三者に販売・提供・移転することはありません。保存先の Firebase（Google LLC）を除き、他の会社やサービスに送りません。
- AIアシスタント（Anthropic）にも、Googleカレンダーの予定のタイトルや説明は送りません（上記のとおり時間帯だけを使います）。
- 開発者が Google ユーザーデータを読むことはありません。例外は、利用者が問い合わせなどで明示的に同意したとき、セキュリティ上の目的（不正利用の調査など）で必要なとき、法令に従うときだけです。

### 4-5. 保存期間と削除

- 取り込んだ予定は、Googleカレンダーで削除・変更されると次の同期で本アプリからも削除・変更されます。
- アドオンの画面で「接続を解除」すると、取り込んだ予定とアカウントの情報を本アプリから削除し、Google へのアクセスも解除します（本アプリから追加した予定は、本アプリにも Googleカレンダーにも残ります）。
- アカウントを削除すると、Google から取り込んだ情報もすべて削除します。
- Google アカウントの [アクセス権の設定](https://myaccount.google.com/permissions) から、本アプリへのアクセスをいつでも取り消せます。

## 5. 保存期間と削除

- 情報は、利用者がアカウントを削除するまで保存します。
- 本アプリの **設定 → アカウントを削除** から、いつでもアカウントとすべてのデータ（予定・タスク・設定・Googleカレンダーから取り込んだ予定・AIのチャット履歴・AIの利用量とプランの記録・送ったアドオンの要望）を削除できます。削除したデータは元に戻せません。
- ストアで加入した有料プランの契約は、アカウントを削除しても自動では解約されません。iPhone では「設定」＞ Apple ID ＞「サブスクリプション」から、それ以外では加入したストアの定期購入の画面から解約してください。Web 版で加入した契約は、アカウントを削除すると終わり、Stripe の顧客の情報も削除します（支払いの記録は、法令と Stripe の規約に従って保管されます）。
- Anthropic に送った情報は、Anthropic の定める保存期間が過ぎると削除されます。
- Appleでサインインを利用していた場合、アカウント削除と同時に Apple との連携も解除します。

## 6. 安全管理

通信はすべて暗号化（HTTPS）されます。保存したデータは、本人だけが読み書きできるようアクセスを制限しています。

## 7. 未成年の利用

13歳未満の方は、保護者の同意を得たうえでご利用ください。

## 8. 改定

本ポリシーを改定する場合は、本ページでお知らせします。

## 9. お問い合わせ

メール：iwase.workslab@gmail.com

# LabCale (ラボカレ) Privacy Policy (English) {#en}

Last updated: January 1, 2027

LabCale (ラボカレ, "the App", available as a mobile app and on the web) is a schedule app for university lab members. This policy explains what information the App collects and how it is used. The Japanese version above and this English version have the same content.

## 1. Information we collect

| Information | When it is collected |
|---|---|
| Email address | When you sign up with email, Sign in with Apple, or Sign in with Google |
| Name (display name) | When Apple or Google provides it at sign-in |
| User ID | An identifier issued by the sign-in service |
| Events, tasks, event packs, culture records, add-on settings (including the selected theme) | When you enter them in the App |
| Google Calendar events (title, start and end time, description, including all-day events), your calendar list (name, ID, whether you can write to it), and the email address of the connected Google account | Only when you connect your Google account in the "Google Calendar" add-on and choose calendars to import |
| Requests you send to the AI, AI replies (chat history), AI suggestions, custom instructions for the AI | When you use the "AI Assistant" add-on |
| Add-on requests (text, use case, device type) and the sender's user ID | When you send a request from "Find more add-ons" |
| AI usage (cost totals) and subscription status (plan, expiry date, where you subscribed and renewal status) | When you use paid add-ons, or buy, renew or cancel a subscription |

In the mobile app, event notifications are scheduled only on your device and are never sent anywhere. Only if you turn on notifications on the web version, we store the notification address issued by your browser, your notification settings, your time zone and the times of upcoming notifications on our server in order to send them. When you turn notifications off or sign out, they are no longer sent to that device.

The App does not access your location, contacts, photos, or other calendars on your device, and does not collect information for advertising or tracking. Subscriptions are paid through the store where you got the App (such as the App Store) in the mobile app, or on a page provided by our payment processor Stripe on the web version; the App never receives your card number or other payment details.

## 2. How we use information

- To identify you and let you sign in
- To save your events and tasks and sync them across your devices
- To investigate problems and answer your questions
- To show your Google Calendar events in the App and, only if you choose "Edit", to apply the changes and deletions you make in the App, and the events you create in the App (only the kinds you choose), to Google Calendar
- To build and suggest schedules with the AI Assistant at your request (including usage limits and abuse prevention)
- To check your subscription status
- To send event notifications to devices where you turned them on in the web version
- To consider new add-ons based on the requests you send

We do not use information for any other purpose.

## 3. Where information is stored and who receives it

- Information is stored in **Firebase** (Firebase Authentication and Cloud Firestore), provided by Google LLC. See [Firebase privacy and security](https://firebase.google.com/support/privacy).
- If you use Sign in with Apple or Sign in with Google, information is exchanged with Apple Inc. or Google LLC to sign you in.
- AI Assistant requests are processed in Firebase **Cloud Functions** (Tokyo region).
- **When you use the AI Assistant** (only after you agree), your request, the titles and times of your events and to-dos (only the period the AI needs), your custom instructions, and the recent conversation are sent to **Anthropic, PBC** (USA, provider of the AI "Claude") to generate a reply. **This data is not used to train Anthropic's models**, as set out in the [Anthropic Commercial Terms of Service](https://www.anthropic.com/legal/commercial-terms) that apply to the API the App uses (see also [Anthropic's explanation](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training)). See the [Anthropic Privacy Policy](https://www.anthropic.com/legal/privacy). You can withdraw consent at any time in the AI Assistant settings.
- Subscriptions are managed with **RevenueCat, Inc.** (USA). RevenueCat receives your user ID and store purchase information (not your email address or events). See the [RevenueCat Privacy Policy](https://www.revenuecat.com/privacy).
- **When you subscribe on the web version**, we use **Stripe** (Stripe, Inc. (USA) and its affiliates) for payment and subscription management. Stripe receives your user ID, email address and the plan you chose (not your events). You enter your card details directly on Stripe's page. See the [Stripe Privacy Policy](https://stripe.com/privacy).
- **When you turn on notifications on the web version**, event notifications (event title and time) are delivered through the push service of your browser's provider (Google, Apple, Mozilla or Microsoft). Their contents are encrypted, so the push service cannot read them.
- When you add an event pack or theme from the add-on store website, the App sends only its name (ID) to the store to download it. Your user ID, email address and events are not sent. The store is hosted on Firebase Hosting.
- We do not share information with third parties without your consent, except as required by law.
- We never sell information or use it for advertising.

## 4. Google user data

The App's use and transfer to any other app of information received from Google APIs will adhere to the [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy), including the Limited Use requirements.

### 4-1. Data accessed

The App accesses the Google Calendar API only after you connect your Google account in the "Google Calendar" add-on and grant permission, using these scopes:

| Scope | When | Data accessed |
|---|---|---|
| `calendar.calendarlist.readonly` | Always | Your calendar list (name, ID, whether you can write to it), shown so you can choose which calendars to import and which calendar to add events to |
| `calendar.events.readonly` | When you choose "View only" | Events in the calendars you choose (title, start and end time, description), from 7 days ago to 60 days ahead |
| `calendar.events` | When you choose "Edit" | Reading the same events, and writing the changes, deletions and new events you make in the App |

The email address of the Google account is used only to show which account is connected.

### 4-2. How Google user data is used

- Google Calendar data is used only to show your events in the App's calendar, to calculate your free time, and, if you choose "Edit", to apply the changes you make in the App to Google Calendar.
- It is never used for advertising, never sold, and never used to train AI or machine learning models.
- Even when you use the AI Assistant, **the titles and descriptions of events imported from Google Calendar are not sent to the AI**. Only the time ranges are used to find free time.
- The App writes to Google Calendar only when you choose "Edit". It writes only the changes and deletions you make in the App, and the events you create in the App (title, time, note) of the kinds you choose to add. With "View only", the App asks for read-only access and never writes to Google Calendar.

### 4-3. Storage

- Imported events (title, time, description), the connected account's email address and the IDs of the calendars you chose are stored in Cloud Firestore as part of your account data, so that the same events appear on all your devices. Data is encrypted in transit and at rest, and access is restricted so that only you can read and write it.
- Google access tokens stay on your device (handled by Google Sign-In in the mobile app, or by your browser on the web) and are never sent to the App's servers. The App's servers never call Google APIs.

### 4-4. Sharing

- We do not sell, share or transfer Google user data to any third party. It is not sent to any company or service other than Firebase (Google LLC), where it is stored.
- Titles and descriptions of Google Calendar events are not sent to the AI Assistant (Anthropic); only time ranges are used, as described above.
- No human reads your Google user data, except with your explicit consent (for example, when you contact us for support), when necessary for security purposes such as investigating abuse, or to comply with the law.

### 4-5. Retention and deletion

- When an event is deleted or changed in Google Calendar, it is deleted or changed in the App at the next sync.
- When you tap "Disconnect" in the add-on, the imported events and account information are deleted from the App and access to Google is revoked (events you added from the App remain in both the App and Google Calendar).
- When you delete your account, all data imported from Google is deleted.
- You can also revoke the App's access at any time from your Google Account's [third-party access settings](https://myaccount.google.com/permissions).

## 5. Retention and deletion

- Information is kept until you delete your account.
- You can delete your account and all data (events, tasks, settings, events imported from Google Calendar, AI chat history, AI usage and plan records, and add-on requests you sent) at any time from **Settings → Delete account** in the App. Deleted data cannot be restored.
- Deleting your account does not cancel a subscription bought through a store. On iPhone, cancel it in Settings > Apple ID > Subscriptions; otherwise, cancel it on the subscriptions page of the store where you subscribed. A subscription bought on the web version ends when you delete your account, and your customer information at Stripe is deleted too (payment records are kept as required by law and Stripe's terms).
- Data sent to Anthropic is deleted after Anthropic's retention period.
- If you used Sign in with Apple, the link with Apple is also revoked when you delete your account.

## 6. Security

All communication is encrypted (HTTPS). Stored data is protected so that only you can read and write it.

## 7. Children

Users under 13 should use the App with a parent's or guardian's consent.

## 8. Changes

We will announce any changes to this policy on this page.

## 9. Contact

Email: iwase.workslab@gmail.com
