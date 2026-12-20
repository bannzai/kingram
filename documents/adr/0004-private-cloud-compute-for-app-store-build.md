# 0004. App Store で配るビルドは Claude を呼ばず、投稿を Private Cloud Compute で作る

## Status

Accepted。`documents/adr/0003-firebase-server-for-ai.md` のうち、AI・サーバーへ送る情報・写真の解析・腸を公開した人の投稿の作り方を置き換える。サーバー (Firebase)・認証・費用の止め方・本番の準備は 0003 のまま。開発者メニューの Claude の道・サーバーの関数 `generateGutPosts` と `analyzeMealPhoto`・Claude の呼び出しの上限を残すことは `documents/adr/0006-remove-claude-path.md` が置き換えた (2026-12-20)。

## Context

- App Store の初回の審査に出す前、owner に「App Store に出す版の AI は Claude だけ」と知らせたところ、owner は「Claude を一切使わない版にしてから出す」と答え、「費用もかからないしPCCでいいんだけど」と補足した (2026-12-18。 https://github.com/bannzai/kingram/issues/147#issuecomment-7835416453 )。写真の解析だけ Claude に残す案は選ばなかった
- 同じ返信で、フォローした人の投稿は最初の版でも「フォロー中」に並べ、端末が作った文をサーバーが受け取ると答えた。アプリを書き換えた人が好きな文を送れる (サーバーは禁止する語と長さでしか止められない) ことを読んだ上での答え
- Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`) は iOS 27 以降・Apple Intelligence に対応した端末と地域だけで使え、通信が要り、利用者ごとに 1 日の依頼の枠がある ( https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute 。2026-12-18 に issue #147 の起票で確かめた)。きんぐらむは iOS 26.0 から入れられるため、使えない利用者がいる
- TestFlight に配ったビルド 1.0 (2) 以降は `generateGutPosts` と `analyzeMealPhoto` を呼ぶ

## Decision

| 項目 | 決定 |
| --- | --- |
| 投稿を作るモデル | App Store で配るビルドは Private Cloud Compute だけを使う。Claude の道 (`generateGutPosts` を呼ぶコード) はコンパイル条件 `DEVELOPER_MENU` のあるビルドにだけ入れ、開発者メニューで選んだ時だけ使う (`Kingram/GutPost/GutPostModel.swift`・`Kingram/GutPost/DailyGutPostSource.swift`) |
| 使えない時 | Private Cloud Compute を使えない端末・許可していない時・作れなかった時は、その日に受け取った投稿か同梱の見本の投稿を出し、Claude には戻さない |
| 写真の解析 | アプリから外す。`NSCameraUsageDescription` も消す |
| 腸を公開した人の投稿 | 公開している人の端末が作った投稿のうち、新しく足したものだけを callable `submitGutPosts` で送る。サーバーは Claude の答えと同じ検査 (`keepAllowedGutPosts`) を通った投稿だけを `publicGuts/{uid}/posts` に保存し、1 人 1 日の数と残す数に上限を置く (`functions/src/public_gut.ts`。値は `documents/DIRECTION.md` の「上限の値」) |
| 送る情報 | 端末から Apple の Private Cloud Compute へ: 食べたもの (食材の名前と量)、歩いた分数、お通じがあったことと旅立った菌の数。自分のサーバーへ: 腸を公開した人の投稿の文とお通じの知らせ (0003 のとおり)。お通じの形と実感はどちらにも送らない |
| サーバーの関数 | `generateGutPosts` と `analyzeMealPhoto` は消さず、デプロイし直さない (TestFlight に配ったビルドが呼ぶため)。Claude の呼び出しの上限 (`functions/src/ai_call_limit.ts`) もそのまま残す |
| 配る前の検査 | `scripts/check-developer-menu-in-app.sh` が、App Store で配るビルドの実行ファイルに `generateGutPosts` が無いこと、どちらの構成にも `analyzeMealPhoto` が無いことを確かめる |

## Consequences

- App Store で配るビルドの利用者の記録は Anthropic へ送られず、その利用者の分の Claude の費用は 0 になる
- iOS 26 の端末と Apple Intelligence に対応していない端末では、腸内SNS の投稿は毎日同梱の見本になる
- 腸を公開している人の投稿は、アプリを書き換えれば検査を通る範囲で好きな文を送れる。通報とブロックは残し、通報が付いたことを知らせる仕組みは足さない (owner の答え)
- プライバシーポリシー・利用規約・ストアの説明文・App Store のプライバシーの申告から、Claude・Anthropic・写真の記述を消し、Private Cloud Compute に送る情報を書く
- 送り先が変わったため、外部の AI に送る前の許可は Claude への許可を使わずに聞き直す (`Kingram/Privacy/AIConsent.swift`)

### うんちの形を知らせる設定 (2026-12-19 に追記)

上の表の「お通じの形と実感はどちらにも送らない」のうち、自分のサーバーへのうんちの形は、腸を公開した人が「うんちの形も知らせる」を入れた時だけ送るように変えた (`documents/adr/0003-firebase-server-for-ai.md` の 2026-12-19 の追記)。Private Cloud Compute へは今までどおり形を送らない
