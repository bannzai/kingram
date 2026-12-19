## 判断の根拠

- 仕様・機能・デザインの判断は `documents/DIRECTION.md` (方向性の文書) を根拠にする。文書に無い問いは可逆な方に決めて、同文書の「決めたこと」に記録する
- プロダクト固有の言葉の意味は `documents/DIRECTION.md` の「用語」で確かめる
- 画面の文言・紹介ページ・ストアの説明文・法務文書を書く時は、`documents/PROJECT.md` の「表現の制約」に従う (病名・利用者本人への効果の断定・予防や改善の断定を書かない。出どころは https://github.com/bannzai/IdeaMemo/issues/413 の「作る時の制約」)

## 値と同梱のデータ

- 作りながら調整する数 (`documents/DIRECTION.md` の「調整値」) は、コードに数を直接書かず、同梱の調整値のファイルに既定値を置き、計算と描画の関数に引数で渡す。新しく調整したい数が出た時は、同じ表と調整値の型に足し、開発者メニューから変えられるようにする
- 食材・栄養素・菌・代謝物・作用・つながりの線・見本の投稿は、コードに直接書かず、同梱のデータのファイルから読む
- 保存するデータの形の決まりは `.claude/rules/swiftdata.md`、開発者メニューの決まりは `.claude/rules/debug-menu-for-verification.md`

## 検証方法

ビルド・テスト・Simulator・ブラウザをどのマシンで動かすかは、このリポジトリでは決めず、ユーザー設定 (`~/.claude/CLAUDE.md` と、verify skill `~/.claude/skills/verify/SKILL.md` の「実行場所の判定」、ios-simulator skill `~/.claude/skills/ios-simulator/SKILL.md` の Phase 1) に従う (`documents/adr/0005-follow-user-settings-for-where-to-build-and-verify.md`)。下は、このリポジトリに固有の入口だけを書く。

- ビルド・単体テスト・UI テスト: CI の `build-and-test` (`.github/workflows/ci.yml`) が流すコマンドと同じものを走らせる。CI は UI テストが長く 1 回 約 100 分かかる (2026-12-19 の run 50454269627)。`build-and-test` は PR の push では動かず、手動起動 (`gh workflow run ci.yml --ref <ブランチ>`) と main への push で動く。手動起動した run は `gh run list --workflow ci.yml --branch <ブランチ> --event workflow_dispatch --limit 1` で特定し、失敗した時は `gh run view <run ID> --log-failed` でログを読む
- 画面の見た目: 確かめたい画面を `KingramUITests` の UI テストで開いて `XCTAttachment(screenshot:)` で添付し (`lifetime` の既定は `.deleteOnSuccess` で、通ったテストの画像が xcresult に残らないため、既存の UI テストと同じく `attachment.lifetime = .keepAlways` にする)、UI テストの結果 (`-resultBundlePath` で出した xcresult) から、CI と同じ `xcrun xcresulttool export attachments --path <xcresult> --output-path tmp/screenshots` で取り出して見る。CI を起動した時は artifact (`screenshots`) を `gh run download <run ID> -n screenshots -D tmp/screenshots` で取り出せる。UI に影響する変更は、この画像を PR に貼ってから完了と報告する
- simtunnel (GitHub Actions の macOS runner 上のリモート iOS Simulator) を使う時: 確かめるブランチを push してから `SIMTUNNEL_REPO=bannzai/kingram ~/ghq/github.com/bannzai/simtunnel/local/simtunnel up <セッション名> --ref <ブランチ> --wait` で起動する (`--ref` を省くと main がビルドされる)。caller workflow は `.github/workflows/simulator-session.yml`。セッション名は `kingram-<worktree 名>` (例: `kingram-issue-12`) にする。終わったら `SIMTUNNEL_REPO=bannzai/kingram ~/ghq/github.com/bannzai/simtunnel/local/simtunnel down <セッション名>` で閉じる。`gh secret list -R bannzai/kingram` に `TS_OIDC_CLIENT_ID` と `TS_OIDC_AUDIENCE` が無い間は、セッションが Tailscale の認証で失敗する
- 到達しにくい状態 (1 週間分の記録がある状態・お通じの後の状態等) は、開発者メニュー (DEBUG ビルドと TestFlight の内部テスト用のビルドだけにある) で作る
- webtunnel (GitHub Actions の Linux runner 上の Chromium) を使う時: caller workflow は `.github/workflows/browser-session.yml`。リポジトリの直下を静的サーバで配信するため、URL のパスはリポジトリ内のパスと同じ。Secrets の要件は simtunnel と同じ
- owner が手元で触る入口: `make` (iOS Simulator にインストールして起動)、`make install-device` (接続中の iPhone にインストールして起動)

## Xcode プロジェクトの構成

- `Kingram.xcodeproj` を唯一の正とする。プロジェクト構成は Xcode の GUI か `project.pbxproj` の直接編集で変える
- Swift ファイルとリソースは `Kingram/`・`KingramTests/`・`KingramUITests/` に置くだけで、それぞれのターゲットのビルドとテストの対象になる (フォルダ同期。`project.pbxproj` の `PBXFileSystemSynchronizedRootGroup`)。ファイルの追加・移動・削除で `project.pbxproj` を編集しない
- `xcodegen generate` を実行しない。`project.yml` をリポジトリに置かない (機械検査: `bash ~/.agents/skills/create-new-app/scripts/check-setup.sh --root .` の `xcode-project-source` 項目)

<!-- ai-review-config begin -->
<!--
このブロックは自動生成です。直接編集せず、テンプレートを更新してから再生成してください。
内容は AI コードレビュー時の挙動指示であり、コードベース自体への規約ではありません。
-->

## レビュー時の応答スタイル

- 応答は日本語で行う

## レビュー範囲外

以下は自動レビューで指摘しない (別の検出経路があるため):

- コンパイルエラー・型エラー (ローカル/CI のビルドで検出される)
- Lint/フォーマット違反 (リンター・フォーマッターで検出される)
<!-- ai-review-config end -->
