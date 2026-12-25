VUKA Ver.1.0.26 — CLOUD ONLY / VUKA ID + PIN
================================================

この版では電話番号OTP・SMS認証・メールOTPを廃止しました。
DriverとLeadは「VUKA ID + 8桁PIN」でログインします。
業務データの唯一の保存先はSupabaseです。

【認証方式】

Driver
  ・氏名、Bike Number、任意のStage招待コード、8桁PINで登録します。
  ・連絡用電話番号は任意で、認証には使いません。
  ・Driver ID（VK-NBO-####）が発行されます。
  ・別の端末ではDriver ID + PINでログインします。

Lead
  ・氏名、Stage名、8桁PINで登録します。
  ・Lead ID（VL-NBO-XXXXXX）が発行されます。
  ・Lead IDは非公開です。Driverに共有するStage招待コードとは別です。
  ・別の端末ではLead ID + PINでログインします。

PIN / 復旧
  ・PINは8桁数字です。単純な連番や同じ数字の繰り返しは拒否します。
  ・PINの原文は業務テーブルに保存しません。Supabase AuthのPassword認証で保護します。
  ・登録時に復旧コードを一度だけ表示します。必ずコピーして安全な場所へ保管します。
  ・復旧コードも原文ではなく、VUKA_AUTH_RATE_SECRETによるHMAC値だけを保存します。
  ・PINを忘れた場合はVUKA ID + 復旧コード + 新しいPINで再設定できます。
  ・再設定成功時は古い復旧コードを無効にし、新しいコードを一度だけ表示します。
  ・PINと復旧コードの両方を失った場合は、VUKA管理者によるサーバー側の本人確認が必要です。

【SMS・メール送信について】

  ・Phone Auth / SMS Providerは使用しません。SMS送信枠やSMS料金に依存しません。
  ・メールOTP、Magic Link、確認メールも使いません。実在するメールアドレスの入力も不要です。
  ・内部ではSupabase Authの標準Email/Password機構を使いますが、サーバー側で
    `@auth.vuka.invalid` の内部IDを自動生成し、`email_confirm=true` でアカウントを作成します。
    この内部IDはログイン画面にも表示せず、メール送信先として利用しません。
  ・Phone providerは無効のままで構いません。外部SMSサービス契約も不要です。
  ・Supabase Authの通常の不正利用防止制限は残ります。VUKA側でも同一IDまたは接続元から
    15分以内に5回ログイン失敗した場合、15分ロックします。これはSMS送信回数の上限ではありません。

【Supabase Authの設定】

Supabase Dashboard > Authentication > Sign In / Providers:
  1. EmailのPassword sign-inを有効化します。
  2. Phone providerは無効のままで構いません。
  3. Anonymous Sign-Insを有効化します（Passengerゲスト用）。
  4. Email confirmation設定は変更不要です。内部ユーザーをサーバー管理APIで確認済みにして作成するため、
     メール確認フローを使用しません。

【Edge Function — vuka-auth】

Driver / Leadの登録・ログイン・PIN復旧は、同梱Edge Functionを通します。
`supabase/functions/vuka-auth/index.ts` を `vuka-auth` という名前でDeployします。

Supabase Edge Function Secretsに次を用意します。
  SUPABASE_URL
  SUPABASE_ANON_KEY または SUPABASE_PUBLISHABLE_KEY
  SUPABASE_SERVICE_ROLE_KEY または SUPABASE_SECRET_KEY
  VUKA_AUTH_RATE_SECRET（32文字以上のランダムな秘密値）

重要：VUKA_AUTH_RATE_SECRETは復旧コードのHMACにも使用します。初回設定後は変更せず、
安全な場所にバックアップしてください。変更すると既存の復旧コードが利用できなくなります。
サービスロールキーと秘密値はHTMLへ貼り付けず、Edge Functionのサーバー環境だけに設定します。
同梱 `supabase/config.toml` はログイン前のFunction呼出を許可します。Function内でID/PINを検証し、
管理者キーはサーバー側だけで使用します。

【URLモード】
  /                  Passenger
  /?mode=driver      Driver
  /?mode=chairman    Lead

PassengerはSupabase匿名セッションで利用できます。Driver / LeadはID + PIN認証を使います。

【クラウドデータ】

Supabaseの次のテーブルが業務データの正本です。
  stages / drivers / rides / ledger_entries
  vuka_profiles / vuka_savings

  ・LeadのStage、Lead ID、Stage招待コード、Driver名簿はSupabaseに保存します。
  ・Driverプロフィール、Ride、収入、経費、貯蓄はSupabaseに保存します。
  ・完了したRideの収入はDBトリガーで台帳に一度だけ記録します。
  ・PassengerのRide、GPS Meter、支払確認もSupabaseに保存します。
  ・ブラウザーに残すのはSupabase Authセッショントークンのみです（IndexedDB）。
  ・Driverプロフィール、Stage、名簿、Ride、Ledger、復旧コードを端末DBへ保存しません。
  ・Service WorkerはHTML・ロゴ・アイコンだけをキャッシュし、Supabase API応答や業務データをキャッシュしません。
  ・通信・DB書込に失敗した場合はエラーを表示し、ローカル保存で成功扱いしません。

【旧バージョンからの移行】

SQLには旧 `vuka_*` クラウドテーブルから新しい正規テーブルへコピーする処理が含まれます。
旧テーブルは監査・ロールバック用に残します。ブラウザーのlocalStorageにしか存在しないデータは
Supabase SQLから読み取れないため、自動移行できません。

以前の匿名Driver / Leadセッションが残っている端末では、ログイン状態のままPINを設定して
既存アカウントへID + PINを追加できます。古いDriver IDとBike Numberの組み合わせでも、
未割当の旧Driverレコードを引き継げる場合があります。LeadのStage所有権は安全のため、
元の認証済みセッションが必要です。

【セットアップ順（将来の公開時）】

  1. Supabase AuthでEmail Password sign-inとAnonymous Sign-Insを有効にします。
     Phone providerはOFFのままで構いません。SMSプロバイダーは設定不要です。
  2. Supabase SQL Editorで `SUPABASE_CLOUD_ONLY_V1_0_26.sql` 全文を実行します。
  3. Edge Function `vuka-auth` をDeployし、上記Secretsを設定します。
  4. ZIP内の `index.html`、`manifest.webmanifest`、`sw.js`、画像、`supabase` フォルダーを
     既存GitHubリポジトリのルートへ配置します。
  5. VercelへDeploy後、Driver登録、別端末ログイン、PIN復旧、Lead登録、Stage招待、Ride、Ledgerを確認します。

【このパッケージで実施した検査】
  ・HTMLのインラインJavaScript構文チェック
  ・Service Worker構文チェック
  ・Edge Function TypeScript静的型チェック（Deno/Supabase本番環境の実行ではありません）
  ・電話OTPエンドポイント / SMS SDK / localStorage業務保存 / 旧ローカルDBフォールバックの不使用確認
  ・HTML・SQL・Edge Functionの認証アクション名／RPC名の照合
  ・SQLの括弧とドルクオートの静的整合性チェック
  ・PWAマニフェストとZIP内部ファイルの整合性チェック

未実施：あなたのSupabaseへのSQL実行、Edge Function Deploy、実ユーザー登録、Vercel Deploy、
本番ネットワーク上の実データテスト。まだ何もアップロード・実行していない前提の配布候補です。

【支払い】
M-Pesa APIには接続しません。Cash / M-Pesaは支払い方法の記録と乗客側の支払確認のみです。

【Supabase公式資料】
Admin createUser: https://supabase.com/docs/reference/javascript/auth-admin-createuser
Anonymous user conversion: https://supabase.com/docs/guides/auth/auth-anonymous/convert
