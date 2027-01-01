# Android 版を Google Play に出す手順（ラボカレ）

Android 版のコードは、このリポジトリに入っています。ビルドは iPhone 版と同じく Codemagic で行います。
この手順書で、Google Play で公開するまでの作業を順番に進めます。Android Studio は使いません。

## はじめに：出し方を選ぶ（2027/1/1 に見直し）

4月の新学期に間に合わせるため、次の A をおすすめします。**まだ決定していません。**

| | A. 先に無料版を出す（おすすめ） | B. はじめから有料プランも付ける |
|---|---|---|
| アカウント | 個人 | 組織（屋号） |
| 前もっているもの | 登録料25ドル、Android を使うテスター12人以上 | 開業届、D-U-N-S、登録料25ドル（自宅住所を出さないならバーチャルオフィスも） |
| ストアに出る情報 | 氏名・国・メールアドレス | 屋号・住所・電話番号・メールアドレス・D-U-N-S |
| 待つ時間 | テスト14日間＋製品版の審査 | D-U-N-S 約1.5か月＋審査 |
| 公開の目安 | 3月中旬 | 3月下旬〜4月（1/15 までに申し込んだ場合。遅れやすい） |
| Android からの有料プラン加入 | できない | できる |

- 個人アカウントは、**アプリ内で販売（収益化）すると、住所もすべて公開されます**。登録のときの「収益化の予定」は「いいえ」を選びます。一度「はい」にすると、あとで戻しても住所が出たままになるという報告があります。
- 有料プランを始めるときは、組織アカウントを作ってアプリを移します（アプリの移行は公式の手続きがあります）。個人アカウントをそのまま組織に変えられたという報告もあるので、そのときに確かめます。定期購入はまだ売っていないので、移行で失うものは少なくて済みます。
- **トレーダー（事業者）の申告**：Google は全アカウントに、EEA・英国の法律での「トレーダー」かどうかの申告を求めています。トレーダーと申告した個人は、2027/3/1 から住所と電話番号が公開されます。配信国を日本だけにすれば「非トレーダー」と申告できるという解説がありますが、**公式ページはまだ確認できていません**。登録のときに、Play Console の説明を読んでから答えます。

### A の日程

| 時期 | やること | だれが |
|---|---|---|
| 〜1/11 | A か B かを決める。帰省中に、家族の Android スマホを借りられるか聞く | あなた |
| 1/12〜1/24 | 手順2〜4（Firebase・鍵・AAB）。無料版用に、購入の画面を Android では出さないようにする | あなた・Claude |
| 1/24 | 2通目のメールの最後に、Android のテスターの募集を1行入れる（目標15〜20人。抜ける人がいるので多めに） | あなた |
| 1/25〜2/7 | 個人アカウントを登録（手順1の代わり）、内部テスト（手順5〜7。手順8の有料プランは飛ばす） | あなた |
| 2/8〜2/21 | クローズドテスト。**12人以上が14日間続けて参加**。その間に見つかった不具合を直す | テスター・Claude |
| 2/22〜3/14 | 製品版の申請と審査（手順9〜10）。1回やり直しになっても間に合う余裕を見ておく | あなた・Claude |
| 3/15ごろ | 公開。`labcale.com` の紹介ページと PR に Android 版を足す | あなた・Claude |

- **間に合わなくても、4月の PR はできます。** Android では、Chrome で `labcale.web.app` を開き、メニューの「ホーム画面に追加」で、アプリのように使えます（予定の通知は Android アプリだけの機能です）。

下の手順1は B（組織アカウント）の場合です。A では、登録のときに「個人」を選び、手順1の屋号・開業届・D-U-N-S は飛ばします。

## 0. 全体の流れ

| 手順 | やること | かかる時間 |
|---|---|---|
| 1 | 屋号で D-U-N-S 番号を取り、Google Play の**組織**アカウントを作る（25ドル） | 約1.5か月（無料の D-U-N-S を待つ時間。その間に手順2〜4を進められる） |
| 2 | Firebase に Android アプリを追加し、Codemagic に値を入れる | 15分 |
| 3 | アップロード鍵（キーストア）を作り、Codemagic に登録する | 20分 |
| 4 | Codemagic で AAB（Google Play に出すファイル）を作る | 20分 |
| 5 | Play Console でアプリを作り、内部テストに出す | 30分 |
| 6 | Googleでサインインのための SHA-1 を登録する | 10分 |
| 7 | スマホで動作を確かめる | 30分 |
| 8 | 有料プラン（定期購入）と RevenueCat を設定する | 1時間〜（反映に最大36時間） |
| 9 | ストアの掲載情報とアプリのコンテンツを入れる | 1時間 |
| 10 | 製品版に出す（Google の審査） | 1〜7日 |

- 確かめるために **Android のスマホ** が1台いります（新しいデベロッパー アカウントは、Android 端末での確認も求められます）。
- 費用：登録料25ドル（1回）、D-U-N-S は無料（標準コース）、バーチャルオフィスを使うならその月額。
- iPhone 版とアカウント・データは共通です。iPhone で作った予定は Android でも見えます。

## 1. Google Play のデベロッパー アカウントを作る（組織アカウント）

ストアに本名と自宅住所を出さないよう、**屋号で「組織」アカウント**を作ります。組織アカウントなら、個人アカウントに求められる「12人・14日のクローズド テスト」もいりません。

順番が大事です。**D-U-N-S の住所をバーチャルオフィスに変えてから** Play Console に登録します。はじめから組織で出す場合は、D-U-N-S が届くまで Play Console の登録は待ちます。

1. **屋号を決める**：漢字とローマ字の両方を決める。商標（[J-PlatPat](https://www.j-platpat.inpit.go.jp/)）と、同じ名前のサービスがないかを確かめる。以後、開業届・D-U-N-S・Play Console で**一字一句同じ表記**にする。
2. **開業届を出す**（e-Tax など）：屋号を書く。控え（受信通知）を保存する（D-U-N-S の申し込みで使うことがある）。税金・扶養への影響が気になる場合は、先に税務署などで確かめる。
3. **バーチャルオフィスを契約する**（自宅住所を出したくない場合）。
4. **D-U-N-S 番号を申し込む**：日本の窓口は東京商工リサーチ（TSR）。無料のコースは30営業日（約1.5か月）、有料のコースは7営業日が目安。住所はバーチャルオフィスにする（自宅で取った場合は、Play Console の登録の前に住所を変える）。
5. D-U-N-S 番号が届いたら、https://play.google.com/console/signup で **「組織」** を選んで登録する。
   - D-U-N-S 番号、法的な組織名（屋号）、住所（D-U-N-S と同じ）
   - 電話番号は `+819012345678` のように、国番号付き・ハイフンなし
   - 公開するデベロッパー名：屋号。メールアドレス：`iwase.workslab@gmail.com`（ストアに表示される）
   - ウェブサイト：`https://neocalendar-b00ab.web.app`（Search Console で所有権を確認済み）
6. 登録料 **25ドル**（1回だけ）を払い、本人確認・電話番号の確認を済ませる。「Android デバイスの確認」を求められたら、スマホに Play Console アプリを入れて確認する。

D-U-N-S を待っているあいだに、手順2〜4（Firebase・アップロード鍵・AAB のビルド）を先に進められます。

## 2. Firebase に Android アプリを追加する

1. [Firebase コンソール](https://console.firebase.google.com/) → プロジェクト `neocalendar-b00ab` → 歯車 →「プロジェクトの設定」。
2. 「マイアプリ」の **「アプリを追加」→ Android** を選ぶ。
   - Android パッケージ名：`com.iwatchsan.neocalendar`
   - アプリのニックネーム：`ラボカレ Android`
   - デバッグ用の署名証明書 SHA-1：空のままでよい（手順6で入れる）
3. **google-services.json をダウンロード** する。リポジトリには入れません（`android/app` に置く必要もありません）。残りの画面は「次へ」で進めて終える。
4. ダウンロードした google-services.json をメモ帳で開き、次の2つを控える。

   | 探す場所 | Codemagic の変数名 |
   |---|---|
   | `"current_key": "AIza…"` の値 | `FIREBASE_ANDROID_API_KEY` |
   | `"mobilesdk_app_id": "1:…:android:…"` の値 | `FIREBASE_ANDROID_APP_ID` |

5. Codemagic → アプリ → **Environment variables** → グループ **`neocalendar`** に、上の2つを追加する（Secure はオフでよい。秘密の値ではありません）。
6. 同じグループに **`GOOGLE_WEB_CLIENT_ID`** があるか確かめる。Web 版の設定（[docs/web-setup.md](web-setup.md) の手順4）で入れたものを、Android の Googleでサインインにも使います。なければ、その手順4で作って入れる。

## 3. アップロード鍵（キーストア）を作る

Google Play に出すファイルには、あなただけが持つ鍵で署名します。この鍵は **自分の PC で作り、自分で保管** します（チャットやリポジトリには絶対に入れないでください）。

1. PowerShell を開き、Java（keytool が入っている）を入れる。
   ```powershell
   winget install Microsoft.OpenJDK.21
   ```
2. **PowerShell をいったん閉じて開き直し**、鍵を作る。
   ```powershell
   keytool -genkeypair -v -keystore "$env:USERPROFILE\Documents\labcale-upload.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   - パスワードを2回聞かれるので、決めて入れる（画面には表示されません）。**このパスワードは必ず控える**。
   - 名前・組織などを聞かれたら、名前だけ入れて残りは Enter でよい。最後に `[no]:` と聞かれたら `yes`。
3. できた `ドキュメント\labcale-upload.jks` と、パスワードを、なくさない場所（USB メモリ・パスワード管理アプリなど）にも保管する。
   - Google Play の「アプリ署名」を使うので、万一なくしても Play Console から鍵を作り直す申請はできます。ただし手間がかかります。
4. Codemagic に登録する：**Team settings**（または個人の **Settings**）→ **codemagic.yaml settings** → **Code signing identities** → **Android keystores** → **Add keystore**。
   - Keystore file：`labcale-upload.jks`
   - Keystore password：手順2のパスワード
   - Key alias：`upload`
   - Key password：手順2のパスワード（同じものにした場合）
   - **Reference name：`neocalendar_upload`**（codemagic.yaml と同じ名前にする）

## 4. Codemagic で AAB を作る

1. Codemagic でアプリを開き、**Start new build** → ブランチ `claude/sharp-cray-tfxo3b`（または main）→ ワークフロー **Android → AAB** を選んで開始する。
2. 終わったら、Artifacts の **`app-release.aab`** をダウンロードする。
3. ログの「署名の SHA-1 を表示」に出ている **SHA1: XX:XX:…** を控える（アップロード鍵の SHA-1。手順6で使う）。

失敗したときは、ログの最後の部分を見せてください。直します。

## 5. Play Console でアプリを作り、内部テストに出す

1. [Play Console](https://play.google.com/console) →「アプリを作成」。
   - アプリ名：`ラボカレ - 研究室のスケジュール`
   - デフォルトの言語：日本語
   - アプリ／ゲーム：アプリ、無料／有料：**無料**（有料プランはアプリ内の定期購入で売る）
   - 宣言の2つにチェックして作成。
2. 左の「テストとリリース」→「テスト」→ **内部テスト** →「テスター」タブ → メーリングリストを作り、自分の Gmail（Android スマホで使っているもの）を入れて保存。
3. 「リリース」タブ →「新しいリリースを作成」。
   - 「Play アプリ署名」の案内が出たら、Google に管理を任せる（おすすめの設定のまま）。
   - 手順4の `app-release.aab` をアップロード → リリース名はそのまま →「次へ」→「保存して公開」。
   - 警告（「難読化ファイルがない」など）は、そのままでかまいません。
4. 「テスター」タブの **「ウェブで参加」のリンク** をスマホで開き、テストに参加 → Google Play からラボカレを入れる。

## 6. Googleでサインインのための SHA-1 を登録する

Android の Googleでサインインは、アプリの署名の SHA-1 を Google に登録しておかないと動きません（エラーの番号 10 など）。登録する SHA-1 は2つです。

| SHA-1 | どこで見るか |
|---|---|
| アップロード鍵 | 手順4のログ（または `keytool -list -v -keystore "$env:USERPROFILE\Documents\labcale-upload.jks" -alias upload`） |
| アプリ署名鍵（Google Play が署名に使う鍵） | Play Console の左のメニュー「テストとリリース」の下の **「アプリの完全性」→「Play アプリ署名」**（「設定を表示」）にある「アプリ署名鍵の証明書」の SHA-1 |

1. Firebase コンソール →「プロジェクトの設定」→「マイアプリ」の Android アプリ →「**フィンガープリントを追加**」で、2つの SHA-1 を1つずつ追加する。
2. Google Cloud コンソール →「API とサービス」→「認証情報」を開き、「OAuth 2.0 クライアント ID」に **Android client (auto created by Google Service)** ができていることを確かめる（数分かかることがあります）。
3. 反映を待つため、10分ほどおいてからスマホで試す。

Googleカレンダー連携も同じ登録で使えるようになります。権限（スコープ）は iPhone 版・Web 版と同じなので、Google の確認（審査）をやり直す必要はありません。

## 7. スマホで確かめる

- [ ] 起動してデモモードにならない（なる場合は手順2の値を確認）
- [ ] メールアドレス・Google・Apple でサインインできる（Apple はブラウザで Apple の画面が開く）
- [ ] iPhone で作った予定が見える／Android で作った予定が iPhone にも出る
- [ ] 予定の通知が届く（初回に通知を許可する）
- [ ] アドオンストアのリンクを開き、「ラボカレで〜」を押すとアプリが開いて追加の確認が出る
- [ ] Googleカレンダー連携（有料プランに入っているアカウントで）：接続して予定が取り込まれる

## 8. 有料プラン（定期購入）と RevenueCat

### 8-1. Play Console で定期購入を作る
1. Play Console →「設定」→「お支払いプロファイル」を作る（販売者として売上を受け取るため。銀行口座も登録）。
2. アプリ →「収益化」→「商品」→「**定期購入**」で、[docs/googleplay/listing.md](googleplay/listing.md) の「定期購入」の表のとおり2つ作る。
   - 商品 ID：`neocalendar_mini_monthly`・`neocalendar_ai_plus_monthly`（iPhone 版と同じ）
   - それぞれに基本プランを追加：ID `monthly`、自動更新、請求期間 1か月、価格を設定 →「有効にする」
   - 定期購入の画面は、アプリを内部テストに一度出したあと（手順5のあと）に使えるようになります。
3. 「設定」→「**ライセンス テスト**」に自分の Gmail を追加する（お金がかからずに試し買いができる）。

### 8-2. RevenueCat に Android アプリを追加する
1. RevenueCat → プロジェクト →「**Apps & providers**」→「+ New」→ **Google Play Store**。
   - Package name：`com.iwatchsan.neocalendar`
2. 「Service Account credentials JSON」が求められる。RevenueCat の画面の案内（「Google Play service credentials」）に沿って、
   Google Cloud でサービスアカウントを作り、Play Console の「ユーザーと権限」で招待して、「財務データの表示」「注文と定期購入の管理」の権限を付け、鍵の JSON を RevenueCat にアップロードする。
   - この JSON は秘密の鍵です。チャットやリポジトリには入れないでください。
   - 権限が有効になるまで、最大で36時間ほどかかることがあります。
3. 「Products」→ Google Play の2つの定期購入を読み込み、Entitlements の **`mini`**・**`plus`** にそれぞれ付ける。
4. Offerings の **`default`** の各パッケージ（ミニ・ライト）に、Google Play の商品を追加する（iPhone の商品と同じパッケージに並べる）。
5. 「API keys」で **Google Play 用の公開 API キー（`goog_` で始まる）** をコピーし、Codemagic のグループ `neocalendar` に **`REVENUECAT_ANDROID_API_KEY`** として入れる。
6. （おすすめ）RevenueCat の Google Play の設定にある「Google developer notifications」の案内に沿って、Play Console の「収益化のセットアップ」にトピックを入れる（解約などがすぐに反映される）。
7. Webhook とサーバー（Cloud Functions）は iPhone 版と共通なので、追加の設定はいりません。

### 8-3. 試す
1. Codemagic で **Android → AAB** をもう一度ビルドし、Play Console の内部テストに新しいリリースとして出す。
2. スマホで「アドオン」→ Googleカレンダー連携のスイッチ → 購入の画面で、テスト用のカードで購入できるか確かめる。

## 9. ストアの掲載情報とアプリのコンテンツ

[docs/googleplay/listing.md](googleplay/listing.md) を見ながら入れます。

- 「拡大」→「**ストアの掲載情報**」：アプリ名・説明・アイコン・フィーチャー グラフィック・スクリーンショット（画像は `docs/googleplay/` にあります）
- 「ポリシー」→「**アプリのコンテンツ**」：プライバシー ポリシー、広告、アプリのアクセス権（審査用のアカウント）、レーティング、ターゲット層、データ セーフティ、アカウント削除の URL、正確なアラームの申告
- アカウント削除の URL：`https://neocalendar-b00ab.web.app/delete-account.html`（`npx firebase-tools deploy --only hosting` で公開されます）

## 10. 製品版に出す

1. 内部テストで問題がなければ、「テストとリリース」→「**製品版**」→「新しいリリースを作成」で、内部テストと同じ AAB（またはそれより新しいもの）を選ぶ。
2. 国と地域に **日本** を入れ、「審査のために送信」。審査は通常1〜7日（初回は長めのことがある）。
3. 公開されたら、`store/public/catalog.json` の `googlePlayUrl` に `https://play.google.com/store/apps/details?id=com.iwatchsan.neocalendar` を入れて、ストアサイトを再デプロイする。

> 個人アカウントで登録した場合は、製品版の前に「クローズド テスト」で **12人以上のテスターが14日間続けて参加**する必要があります（組織アカウントなら不要）。

## 11. （あとで）Google Play への自動アップロード

2回目からは、Codemagic のワークフロー **Android → Google Play（内部テスト）** で、ビルドしたものを自動で内部テストに送れます。

1. 手順8-2で作ったサービスアカウントに、Play Console の「ユーザーと権限」で「**テスト トラックへのアプリのリリース**」の権限も付ける（新しく作ってもよい）。
2. その鍵の JSON の中身を、Codemagic のグループ `neocalendar` に **`GCLOUD_SERVICE_ACCOUNT_CREDENTIALS`**（**Secure をオン**）として入れる。
3. ワークフロー **Android → Google Play（内部テスト）** でビルドすると、下書きとして内部テストに届く。Play Console で確かめてから公開する。

## うまくいかないとき

| 症状 | 原因と対処 |
|---|---|
| ビルドの「設定の確認」で止まる | 書かれている変数を、グループ `neocalendar` に入れる。`CM_KEYSTORE_PATH` なら、キーストアの Reference name が `neocalendar_upload` か確認 |
| 起動するとデモモードになる | `FIREBASE_ANDROID_API_KEY`・`FIREBASE_ANDROID_APP_ID` の値を確認して、ビルドし直す |
| Googleでサインインで「エラー 10」「Developer console is not set up correctly」 | 手順6の SHA-1（とくに Play のアプリ署名鍵のもの）が登録されていない。登録して10分ほど待つ |
| Googleでサインインで何も起きない／キャンセルになる | `GOOGLE_WEB_CLIENT_ID` が Firebase のプロジェクトの「Web client (auto created by Google Service)」の ID か確認 |
| Appleでサインインでエラー | Apple の Services ID の「Return URLs」に `https://neocalendar-b00ab.firebaseapp.com/__/auth/handler` があるか確認（[docs/codemagic-setup.md](codemagic-setup.md) の Apple の設定） |
| 購入の画面で「購入の設定がまだ済んでいません」 | `REVENUECAT_ANDROID_API_KEY` を入れてビルドし直す |
| 購入の画面にプランが出ない | Play の定期購入が「有効」か、RevenueCat の Offering `default` に Google Play の商品が入っているか、サービスアカウントの権限が反映されたか（最大36時間）を確認 |
| 通知が来ない | スマホの「設定」→「アプリ」→ ラボカレ →「通知」がオンか確認 |
