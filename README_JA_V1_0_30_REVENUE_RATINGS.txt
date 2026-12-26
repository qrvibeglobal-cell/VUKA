VUKA Ver.1.0.30 — Revenue Confirmation & Driver Ratings

今回の変更
- Passengerの完了操作では公式Ledger収入を生成しません。
- PassengerのGood/Bad評価をdrivers.good_ratings / bad_ratingsへ集計します。
- SAFE RIDESは完了したPassenger乗車のGood評価数として再集計します。
- Driver自身が実受取額を入力して「Complete & record ride」を実行したときだけ、Driver売上をLedgerへ記録します。
- PassengerのQRペアリング画面に評価を表示します。
- DriverのID & ProofカードにRATINGを表示します。

SQL
- 以前成功したV1.0.26のベースSQLは再実行しません。
- このV1.0.30 SQLにはV1.0.29 Guest/GPS SQLを安全な形で含めたうえで、会計・評価の更新を加えています。
- V1.0.30 SQLを1回実行してください（同ファイルの再実行も想定した構成）。
- 旧Passenger推定収入のride_incomeレコードは非公開の監査テーブルへ退避してから公式Ledgerから除外します。

GitHub
- index.html, sw.js, manifest.webmanifest, VUKA_V1_0_30_RELEASE.html を置き換えます。
- 既存のロゴ、icons/、brand-options/、過去SQLファイル、supabase/functions/vuka-auth/index.tsは保持してください。
- service worker cache versionは1.0.30に更新されています。

認証
- 既存の vuka-auth Edge Function 1.0.28 はそのまま使用できます。再デプロイは不要です。
- Passengerはアカウント不要。Driver/LeadはID + PIN。SMS / Email OTPは利用しません。

検証範囲
- HTML/JS・Service Workerの構文と静的なSQL/RPC名・列参照は検査します。
- 実Supabase・実ブラウザー・実PDF保存・実GPSの本番動作は、デプロイ後のテストが必要です。


追加更新 Ver.1.0.31 — WhatsApp / QR sticker promotion
- PassengerのWhatsApp安全共有・乗車共有・乗車計画メッセージ末尾にVUKA公式案内を追加。
- English: Verify your ride & check fair fares for free: https://vuka-go.vercel.app/
- Swahili選択時はスワヒリ語の案内文に自動切替。
- Driver / Lead両方のA4 QRステッカーとプレビューにも同じ公式案内とURLを追加。
- Service Workerキャッシュ名を1.0.31へ更新。
