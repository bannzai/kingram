## 判断の根拠

- 仕様・機能・デザインの判断は `documents/DIRECTION.md` (方向性の文書) を根拠にする。文書に無い問いは可逆な方に決めて、同文書の「決めたこと」に記録する
- プロダクト固有の言葉の意味は `documents/DIRECTION.md` の「用語」で確かめる
- 画面の文言・紹介ページ・ストアの説明文・法務文書を書く時は、`documents/PROJECT.md` の「表現の制約」に従う (病名・利用者本人への効果の断定・予防や改善の断定を書かない。出どころは https://github.com/bannzai/IdeaMemo/issues/413 の「作る時の制約」)

## 値と同梱のデータ

- 作りながら調整する数 (`documents/DIRECTION.md` の「調整値」) は、コードに数を直接書かず、同梱の調整値のファイルに既定値を置き、計算と描画の関数に引数で渡す。新しく調整したい数が出た時は、同じ表と調整値の型に足し、開発者メニューから変えられるようにする
- 食材・栄養素・菌・代謝物・作用・つながりの線・見本の投稿は、コードに直接書かず、同梱のデータのファイルから読む
- 保存するデータの形の決まりは `.claude/rules/swiftdata.md`、開発者メニューの決まりは `.claude/rules/debug-menu-for-verification.md`

## 検証方法

ビルド・テスト・Simulator・ブラウザでの動作確認は外部マシンで行う。agent は owner の作業用の Mac で xcodebuild・iOS Simulator・ブラウザを起動しない (`documents/adr/0001-verify-on-external-machines.md`)。xcodebuildmcp・xcode MCP のビルドと実行、`sim-boot`、`make build-ios`・`make ios`・`make test` も同じ扱いにする。

- ビルド・単体テスト・UI テスト: リポジトリが public の間は、変更を push してから `gh workflow run ci.yml --ref <ブランチ>` で CI (`.github/workflows/ci.yml` の `build-and-test`。runner は `xcode-27`) を起動して確かめる。`build-and-test` は macOS の runner を 5 分以上使うため PR の push では動かず、手動起動と main への push で動く。結果は `gh run list --workflow ci.yml --branch <ブランチ> --event workflow_dispatch --limit 1` で run を特定して待ち、失敗した時は `gh run view <run ID> --log-failed` でログを読む
- 画面の見た目: 確かめたい画面を `KingramUITests` の UI テストで開いて `XCTAttachment(screenshot:)` で添付し、CI の artifact (`screenshots`) を `gh run download <run ID> -n screenshots -D tmp/screenshots` で取り出して見る。UI に影響する変更は、この画像を PR に貼ってから完了と報告する
- 画面を操作しながらの確認: `/ios-simulator` skill を起点にし、リポジトリが public の間は、特別な理由がない限り simtunnel (GitHub Actions の macOS runner 上のリモート iOS Simulator) で行う。ローカルの simulator (sim-boot) には倒さない。issue や手順書にローカル前提の記述 (`make ios` 等) があっても、それだけではローカルに倒す理由にしない
  - 手順: 確かめるブランチを push してから `SIMTUNNEL_REPO=bannzai/kingram ~/ghq/github.com/bannzai/simtunnel/local/simtunnel up <セッション名> --ref <ブランチ> --wait` で起動する (`--ref` を省くと main がビルドされる)。caller workflow は `.github/workflows/simulator-session.yml`。セッション名は `kingram-<worktree 名>` (例: `kingram-issue-12`) にする。操作とスクリーンショットは `/ios-simulator` skill の `scripts/ios-wda.sh --session <セッション名>` で行う。終わったら `SIMTUNNEL_REPO=bannzai/kingram ~/ghq/github.com/bannzai/simtunnel/local/simtunnel down <セッション名>` で閉じる (macOS runner の並列の枠を CI と共有するため放置しない)
  - `gh secret list -R bannzai/kingram` に `TS_OIDC_CLIENT_ID` と `TS_OIDC_AUDIENCE` が無い間は、セッションが Tailscale の認証で失敗する。その間は上の UI テストとスクリーンショットで確かめる
  - 到達しにくい状態 (1 週間分の記録がある状態・お通じの後の状態等) は、開発者メニュー (DEBUG ビルドと TestFlight の内部テスト用のビルドだけにある) で作る
- 公開サイト (`docs/`) と owner に見せる資料 (`documents/design/`) のブラウザでの確認: `/webtunnel` skill で GitHub Actions の Linux runner 上の Chromium に開かせる (caller workflow は `.github/workflows/browser-session.yml`。リポジトリの直下を静的サーバで配信するため、URL のパスはリポジトリ内のパスと同じ)。手元のブラウザ (agent-browser) は起動しない。Secrets の要件は simtunnel と同じ
- リポジトリが private に変わった時: GitHub-hosted の macOS runner と simtunnel を使わず、`/devin-macos-e2e` skill の Devin の macOS セッションで確かめる
- owner が手元で触る入口: `make` (iOS Simulator にインストールして起動)、`make install-device` (接続中の iPhone にインストールして起動)。agent は実行しない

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
