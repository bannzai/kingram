# 0003. Firebase のサーバーを足し、写真の解析・AI の投稿・腸の公開とフォローに使う

## Status

Accepted。`documents/adr/0002-on-device-only-infrastructure.md` を置き換える。 AI・サーバーへ送る情報・写真の解析・腸を公開した人の投稿の作り方は `documents/adr/0004-private-cloud-compute-for-app-store-build.md` が置き換えた (2026-12-18)。Claude の API を Functions から呼ぶことは `documents/adr/0006-remove-claude-path.md` が置き換え、Claude を呼ぶ関数とコードを消した (2026-12-20)。

## Context

- owner が 2026-12-05 に main の版を手元で動かし、写真から食事を記録すること・サーバーの AI が投稿を作ること・腸を名前なしで公開してフォローし合うことを求め、サーバーを足すと決めた (要件の記録: https://github.com/bannzai/kingram/issues/21 )
- owner の承認 (2026-12-05。 https://github.com/bannzai/kingram/issues/21#issuecomment-7435733820 ): 写真と記録の一部の送信・Firebase の新規作成・従量課金 (月 10 USD まで) を進めてよい。Claude の API は鍵を持たない認証 (Workload Identity Federation) で呼ぶ。owner が承認した Firestore の型 (issue #28・#30 の本文) で作る
- 構成は owner の別のアプリ bannzai/snapmon の `functions/` と同じにする (要件の記録の表の owner の答え)

## Decision

| 項目 | 決定 |
| --- | --- |
| DB | 記録 (食べたもの・活動・お通じ・実感) は今までどおり端末内の SwiftData だけに置く。Firestore には、owner が承認した型 (`User`・`PublicGut`・`PublicGutPost`・`StoolNotice`・`Following`・`Block`・`Report`・`AIDailyCount`) だけを置く。読み書きの範囲は `firebase/firestore.rules` |
| バックエンド | Firebase Functions (第 2 世代・asia-northeast1)。アプリは Firestore を直接読み書きせず、`functions/src/index.ts` の callable だけを呼ぶ |
| 認証 | Firebase の匿名ログイン。名前・メールアドレスを持たない。Functions は App Check (実機は App Attest) を通った呼び出しだけを受ける |
| AI | Claude の API (`claude-haiku-5-5`) を Functions から呼ぶ。認証は Workload Identity Federation で、API キーを持たない (`functions/src/anthropic.ts`) |
| 画像等のストレージ | 持たない。写真は Functions に送って解析するだけで保存しない |
| Analytics・クラッシュの収集 | 今までどおり SDK を入れない |
| 課金 | 持たない (無料) |

### サーバーへ送る情報 (owner の返答)

写真、食べたもの (食材の名前と量)、歩いた分数、お通じがあったことと旅立った菌の数。お通じの形と実感は送らない。腸を公開した人の AI の投稿と、お通じの知らせ (旅立った菌の数と日時) は、フォローした人が読める置き場に保存する。

### 費用の止め方 (月 10 USD)

1. Functions が Claude を呼ぶ前に、1 人 1 日の回数と全体の 1 日の回数を Firestore の transaction で予約し、上限を超えた呼び出しは Claude を呼ばずに `limitReached` を返す (`functions/src/ai_call_limit.ts`)。上限の数は、全体の 1 日の上限 × 31 日 × 1 回の最悪の費用が 10 USD 以下になるように決め、単体テストで確かめる
2. GCP の予算アラートと、額が 3 倍の切り替え用の予算 (gcp-alert-setup skill)
3. 呼び出しを止める切り替え: owner が `service-maintenance on kingram` を実行すると、Functions は Claude を呼ばずに `limitReached` を返し、アプリはメンテナンス中の画面を出す (`functions/src/maintenance/`・`Kingram/Server/MaintenanceResolver.swift`)

## Consequences

- 端末の外に記録の一部が出る。プライバシーポリシーと App Store のプライバシーの申告に、送る情報 (上の節) と、名前を持たない匿名の ID で扱うことを書く
- 本番の Functions から Claude を呼ぶには、owner が Claude Console の Workload identity で Functions のサービスアカウントを受け入れる設定を作り、ID を https://github.com/bannzai/kingram/issues/11 に書く必要がある。それまでは AI の操作が失敗し、アプリは見本の投稿と「写真を読み取れませんでした」を出す。owner が 2026-12-07 にこの設定を作り、ID を `functions/src/anthropic.ts` の `KINGRAM_PROD_FEDERATION_ENV` に書いた (https://github.com/bannzai/kingram/pull/55 )
- Firebase の設定ファイル (`GoogleService-Info.plist`) はリポジトリに入れない。設定ファイルの無いビルド (CI・手元) はサーバーの機能を出さずに動く
- ほかの人に見えるのは AI が作った投稿とお通じの知らせだけで、利用者が打った文字は見えない。通報とブロックを置く

### 本番の準備

2026-12-06 に owner の承認 ( https://github.com/bannzai/kingram/issues/28#issuecomment-7450501969 ) で `kingram-prod` を作った (firebase-project-setup skill。課金アカウントは snapmon-prod と同じ。dev のプロジェクトは作らず、開発は Emulator で行う)。同じ作業で次を置いた。

- Functions の実行サービスアカウント `kingram-functions@kingram-prod.iam.gserviceaccount.com` (`functions/src/service_account.ts`。ロールは datastore.user・logging.logWriter・monitoring.metricWriter・cloudtrace.agent)
- 匿名ログイン、iOS アプリの登録と App Check の App Attest
- 予算アラート (通知用 1,500 円と、メンテナンスの切り替え用 4,500 円) とエラーのログの急増のアラート
- 削除の保護 (lien・Firestore の削除保護と日次のバックアップ)

Firestore の TTL は `firebase/firestore.indexes.json` の `stoolNotices.expireDateTime` と `aiDailyCounts.expireDateTime` で配る。

### 開発用のビルドで投稿を Private Cloud Compute でも作る (2026-12-12 に追記)

owner の依頼 ( https://github.com/bannzai/kingram/issues/98 ) で、開発者メニューのあるビルド (DEBUG) だけ、自分の腸の投稿を作るモデルに Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`) を選べるようにした (`Kingram/GutPost/GutPostModel.swift`)。選ぶと、サーバーへ送っているのと同じ記録の一部 (上の「サーバーへ送る情報」のうち写真を除くもの) が、端末から Apple のサーバーへ送られる。

- 配るビルド (Release) は今までどおり Claude の道だけで作り、保存してある選択を読まない。配るビルドでどちらを使うかは、2 つの道の投稿を比べた報告 (issue #98 のコメント) を見て owner が決める。配るビルドに入れる時に、プライバシーポリシーと App Store の申告を直す
- Private Cloud Compute の型は Xcode 27 (Swift 6.4 以降) の SDK にしかない。CI と配布は Xcode 26 でビルドするため、その版のビルドではこの選択肢は「使えない」と出るだけになる
- 呼ぶには `com.apple.developer.private-cloud-compute` の entitlement を持つ署名が要る。kingram の App ID (`app.bannzai.kingram`) では Capability を有効にしておらず、`Kingram/Kingram.entitlements` にも足していない (足すと配布の profile 2 枚の発行し直しが要る。`documents/ios-testflight-distribution.md`)
- 腸を公開した人の投稿 (フォローした人に見える投稿) は、今までどおりサーバーが Claude で作ったものだけを保存する

### TestFlight の内部テスト用のビルドでも Private Cloud Compute を選べるようにする (2026-12-13 に追記)

owner の依頼 ( https://github.com/bannzai/kingram/issues/102 ) で、開発者メニューを DEBUG ビルドと TestFlight の内部テスト用のビルド (コンパイル条件 `DEVELOPER_MENU`) に出すようにした。上の 2026-12-12 の追記のうち、Xcode の版・entitlement・申告の扱いを次のとおり置き換える。

- CI の `build-and-test` と配布は Xcode 27 でビルドし、Private Cloud Compute の型を含める (CodeQL の解析は Xcode 26 のまま)
- `Kingram/Kingram.entitlements` に `com.apple.developer.private-cloud-compute` を足した。App ID の Capability と配布の profile は `documents/ios-testflight-distribution.md` の手順で整える
- TestFlight は内部テスターだけに配っているため、プライバシーポリシーと App Store の申告は変えない。App Store で配るビルドは開発者メニューを持たず、今までどおり Claude の道だけで作る

### うんちの知らせを送る側の設定と、うんちの形の送信を足す (2026-12-19 に追記)

owner の答え ( https://github.com/bannzai/kingram/issues/154 の本文の「2026-12-19 11:35 の owner の答えで変わったこと」と 2026-12-19T02:39:47Z のコメント) で、上の「サーバーへ送る情報」のうち、うんちの知らせと形の扱いを次のとおり置き換える。

- 腸を公開している人 (送る側) が、腸の公開とフォローの画面で「フォローした人にうんちを知らせる」「うんちの形も知らせる」を決める。どちらも既定は切で、形の設定は知らせる設定が入っている時だけ入る。設定は端末の UserDefaults に置き、サーバーには置かない。公開をやめた時と「自分のデータを全部消す」の時は既定に戻す
- 知らせる設定が切の時は `noticeStool` を呼ばない。形の設定が入っている時だけ、知らせにうんちの形 (`StoolForm` の rawValue) を足して送る。サーバーは形を知らせの Optional の値として保存し、フォローした人に返す。形の無い知らせ (設定が切・形を送らない前の版のアプリ) は形の無い知らせのまま返す
- 実感と、Private Cloud Compute へ送る記録の一部 (うんちの形を含まない) は変えない
