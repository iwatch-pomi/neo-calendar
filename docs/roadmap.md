# 今後の予定と注意点

2026年12月23日時点のまとめです。済んだら「状態」を更新してください。

関係する資料：
- 旧ラボカレの終了と引き継ぎ（お知らせ文・メール・切り替え手順）：`docs/legacy-migration.md`
- Google の審査：`docs/google-verification.md`
- Web 版の有料プラン（Stripe）：`docs/web-billing-setup.md`
- Android（PWA）：`docs/android-setup.md`
- Web 版の予定の通知：`docs/web-push-setup.md`
- App Store の提出と審査への返信：`docs/appstore/`

## 今の状況

- **iPhone 版**：審査待ち（12/30 に、Android の話を消した 1.0.1 の新しいビルドで再提出。Guideline 2.3.10 の指摘への対応）。
- **Google の審査**：返事待ち。12月末の指摘（`web.app` のホームページは不可）に対応し、12/30 にホームページとプライバシーポリシーを `about.labcale.com` に移して送信し直し、メールにも返信した。審査が終わるまで、アプリ名・ロゴ・URL・スコープを変えない。デモ動画（YouTube の限定公開）と、Vercel の TXT・`about` のレコードも消さない。
- **Android**：Google Play には出さず、Web 版を「ホーム画面に追加」して使ってもらうことに決定（2027/1/1）。案内のしくみは作成済み。1/2 に、当面 iPhone と Web だけで進めると改めて決定。見直す目安は `docs/android-setup.md`。
- **有料プラン**：iPhone は App Store、Web は Stripe で、同じ値段（150円・480円）で売る。二重課金を防ぐしくみまで作成済みで、Stripe の準備が済むまでオフ（2027/1/1）。`docs/web-billing-setup.md`。
- **PR**：4月の研究室配属に向けた計画を作成（2027/1/1）。`docs/pr-plan.md`。
- **Web 版**：旧ラボカレのユーザーを受け入れられるようにした（設定 → 旧ラボカレから引き継ぐ）。
- **既存ユーザーへのメール**：12/23 に1通目を送信済み。

## 予定

| 時期 | やること | 状態 |
|---|---|---|
| 12/23〜 | Functions をデプロイ（有料プランが消えないようにする修正。PowerShell。下の「コマンド」） | 済み |
| 12/23〜 | Codemagic の「Web → Firebase Hosting」を実行（チャットの削除・コピーと、有料プランの修正） | 済み（12/30 に 1.0.1 を公開） |
| 12/22 | 旧ラボカレのブランチ `claude/shutdown-notice` を本番のブランチ（`claude/labocale-research-scheduler-czuqub`）にマージ（お知らせを公開） | 済み |
| 12/23 | 既存ユーザーへ1通目のメール | 済み |
| 12/23 | Google の審査に送信（ホームページの再審査と、カレンダーの権限） | 修正の依頼が来た |
| 12/30 | about.labcale.com を Firebase Hosting（`neocalendar-b00ab`）に追加し、Vercel に CNAME を追加 | 済み |
| 12/30 | Google Cloud の URL を about.labcale.com に変えて送信し直し、メールに返信 | 済み（返事待ち） |
| 12/30 | ストアサイトと Functions をデプロイ | 済み |
| 12/30 | Codemagic で iOS（1.0.1）をビルド → App Store に再提出 | 済み（審査待ち） |
| 審査が通りしだい | iPhone 版を公開 | 審査待ち |
| 12/23 | Search Console で labcale.com の所有権を確認（Vercel に TXT レコードを追加） | 済み |
| 12/30 | labcale.com のトップを、新しいラボカレの紹介ページに書き直して公開（「今も使えます」を最初に出す） | 済み |
| 12/30 | 切り替えたあとの URL を決定：labcale.com = 紹介ページ、app.labcale.com = ラボカレ本体、about.labcale.com = アドオンストアと規約 | 済み |
| 12/30 | Firebase 用の紹介ページを公開（https://labcale-home.web.app ）。表示と、古い URL からの転送を確認 | 済み |
| 12/30 | app.labcale.com の CNAME と、labcale.com の所有権の確認用の TXT（`hosting-site=labcale-home`）を Vercel に追加（1/12 の予定を前倒し。labcale.com の A レコードは 2/1 まで変えない） | 済み（証明書の発行と、API キーのウェブサイトの制限への追加も済み） |
| Google の審査のあと | OAuth クライアント（Web）の JavaScript 生成元に `https://app.labcale.com` を足す | 未 |
| 1/1 | タブの並び替え（1.1.0）を Web 版で公開 | 済み |
| 〜1/11 | Stripe に登録する（本人確認に数日かかることがある）。特定商取引法の表記の氏名・住所・電話番号をどう書くか、帰省中に家族と決める | 未 |
| 1月中 | Web 版の通知を試す。まずパソコンと自分の iPhone（Safari でホーム画面に追加）で、そのあと知り合いの Android で数日（`docs/web-push-setup.md` の手順1〜3） | 未 |
| 5月ごろ | 利用者の数と声を見て、Android 版を出すか考える（目安は `docs/android-setup.md`） | 予定 |
| Google の審査の**あと** | Web 版の通知をみんなに公開する（同 手順4。プライバシーポリシーの差し替えと一緒に） | 未 |
| 1月中 | Stripe のテスト環境で確かめる（`docs/web-billing-setup.md` の手順3〜5） | 未 |
| iPhone 版 1.0.1 の審査が通ったら | 続けて iPhone 版 1.2.0 を出す（「Web で契約中」で購入を止めるしくみ入り） | 未 |
| iPhone 版 1.2.0 の公開と、Google の審査の**あと** | Web 版で有料プランの販売を始める（手順6）。目標は 2月中（3月の PR の前） | 未 |
| 1/24（日） | 2通目のメール（あと1週間） | 予定 |
| 1/30（土） | 3通目のメール（明日で終了） | 予定 |
| 1/31（日） | 旧ラボカレ終了（この日の終わりまで） | 予定 |
| 2/1（月） | labcale.com を Firebase の紹介ページに切り替える | 予定 |
| 〜1/11 | PR のコピーを決める | 未 |
| 1/12〜 | PR の準備（日程は `docs/pr-plan.md`） | 予定 |
| 2/28まで | 旧ラボカレのデータ（Supabase）を削除し、Vercel と Supabase を解約 | 予定 |

### コマンド（Functions とストアサイトのデプロイ）

PowerShell で、`C:\Users\iwashi-HU\Documents\neo-calendar` から実行します。

```bash
git pull
```

```bash
npm --prefix functions ci
```

```bash
npx firebase-tools deploy --only functions
```

**Google の審査が終わるまでは、`hosting` を付けません**（プライバシーポリシーが変わるため）。終わったあとは `--only functions,hosting` にします。

- 「Deploy complete!」と出れば完了です。
- `EBADENGINE`（Node.js の版の注意）は無視してかまいません。
- `npm audit fix --force` は実行しないでください。

## わかっている注意点

### Google サインインの画面に「firebase」や英語が出る

- Google の審査（ブランドの確認）が通ると、アプリ名「ラボカレ」とロゴが出るようになります。
- Web 版では、審査のあとも「neocalendar-b00ab.firebaseapp.com」と出ることがあります。2/1 の切り替えのときに、次の3つで直します。
  1. Codemagic の環境変数 `FIREBASE_AUTH_DOMAIN` を `app.labcale.com` にして、Web 版をビルドし直す。
  2. Google Cloud の OAuth クライアント（Web）の「承認済みのリダイレクト URI」に `https://app.labcale.com/__/auth/handler` を足す。
  3. Apple の Services ID の Return URL にも `https://app.labcale.com/__/auth/handler` を足す。
- **about.labcale.com に移して送信し直したあとは、審査が終わるまで OAuth 同意画面の URL やドメインを変えないでください。** 審査がやり直しになることがあります。

### 既存ユーザーは、まだ有料機能を使えない

- 有料プランは、iPhone 版の公開か、Web 版（Stripe）の販売開始のあとに買えるようになります。**Web の販売は、必ず iPhone 版 1.2.0 を公開してから始めます**（1.0.1 は Web の契約を知らず、二重に買えてしまうため）。
- Google の審査が通るまでは、Googleカレンダー連携を使えるのはテストユーザー（最大100人）だけです。Googleでサインインすること自体は、だれでもできます。

### labcale.com の切り替えの準備（TXT レコード）

- TXT レコードは今のうちに追加しておけます。追加しても、今の旧ラボカレには影響しません。
- **labcale.com の DNS は Vercel で管理しています**（12/23 に確認。ネームサーバーは ns1・ns2.vercel-dns.com）。TXT レコードは Vercel の Domains → labcale.com → DNS Records で追加します。**Vercel を解約する前に、DNS をお名前.com などへ移してください**（消すと labcale.com が開けなくなります）。移すレコードは、Search Console の TXT、`about` の CNAME（neocalendar-b00ab.web.app）、`app` の CNAME、labcale.com の A レコードと、labcale.com の TXT（`hosting-site=labcale-home`）、旧ラボカレのメール送信（Resend）用の `_dmarc`・`resend._domainkey`・`rsend`・`send`（メール送信を続けるなら）です。2/1 に旧ラボカレのプロジェクトから labcale.com を外すときも、Vercel の Domains から labcale.com 自体は消しません。
- TXT レコードでやること：
  - Firebase Hosting の `labcale-home` サイトに、カスタムドメイン labcale.com を追加する（所有権の確認）。
  - （12/23 に済み。TXT レコードは消さない）Search Console で labcale.com の所有権を確認する。あとで Google の同意画面に labcale.com を足すときに必要です。
- メールの設定（MX レコード）があれば、消さないようにしてください。
- 2/1 に A レコードを変えてから SSL 証明書が出るまで、数時間〜最大24時間かかることがあります。人の少ない時間に切り替えてください。
- 切り替えの日のほかの作業は、`docs/legacy-migration.md` の「切り替えの日」にあります。

## ほかの注意点

### メールを送る前に（12/23）

1. **自分の旧ラボカレのデータで試す。** 「すべて（.json）」を書き出し、Web 版で取り込みます。テストはデモデータで行ったので、本物のデータでの確認が一番確実です。
2. Web 版の再ビルドと、旧ラボカレのマージが済んでいるか確認する。
3. 自分宛てに1通送って、リンクと改行を確かめる。
4. 宛先は必ず **BCC** にする（To や CC に入れると、ほかの人のアドレスが見えてしまう）。

### iPhone 版

- **iPhone 版と、iPhone 版から開くページ（ストアサイト・プライバシーポリシー・利用規約）には、Android や Google Play の名前を書かない。** 審査で止まります（Guideline 2.3.10）。Android を PWA で案内するようになっても同じです。
- App Store Connect で「手動でリリース」にしておくと、公開日を自分で決められます。
- 公開したら、次を更新します。
  - ストアサイトの `store/public/catalog.json` の `appStoreUrl`（そのあと hosting をデプロイ）
  - 旧ラボカレのお知らせの「iPhone 版：準備中」（LAB-Calendar の `components/ShutdownNotice.tsx` と `lib/migration.ts`）
  - 2通目以降のメールの文面（App Store のリンクを入れる）
- **App Store Small Business Program** に申し込むと、手数料が 30% から 15% になります。課金が始まる前の申し込みがおすすめです。
- 年末年始は、審査が遅くなることがあります。

### Android（PWA）

- 予定の通知は、作成済みで、まだ公開していません（`docs/web-push-setup.md`）。本物の Android で数日試し、プライバシーポリシーを差し替えてから公開します。圏外では届かず、省電力で遅れることがあります。
- 有料プランは、Web 版の販売を始めるまで加入できません（無料の機能は使えます）。
- LINE や Instagram の中のブラウザでは、追加も Googleでサインインもできないので、Chrome で開いてもらいます。

### ドメイン・後片付け

- labcale.com がメインのドメインになるので、自動更新になっているか確認してください。
- メールの宛先を書き出した CSV は、送り終わったら削除してください。
- 2/28 のデータ削除と、Vercel・Supabase の解約をカレンダーに入れておいてください。
