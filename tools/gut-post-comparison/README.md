# 菌の投稿を Private Cloud Compute で作る実行

同じ見本の記録 (`requests.json`) から、Private Cloud Compute (PCC) の道で菌の投稿を作り、
アプリと同じ残す判定 (`Kingram/GutPost/GutPostWriter.swift` の `allowedGutPosts`) を当てて JSON に書く (https://github.com/bannzai/kingram/issues/98 )。

PCC は GitHub Actions の macOS の runner (仮想マシン) では動かないため、余った Mac (`bannzai-mbp-3`。macOS 27 と Xcode 27) で動かす。

## 前提

- PCC の entitlement (`com.apple.developer.private-cloud-compute`) を Capability で有効にした App ID の、macOS の開発用 provisioning profile と、その profile に入っている Apple Development の証明書 (動かす Mac の Keychain にあるもの)。署名の無い実行ファイルは `ModelManagerError Code=1046` で、profile の無い ad hoc の署名で entitlement を付けると起動の時に止められる (issue #98 の実測)
- 2026-12-12 の実行では、kingram の App ID で Capability を有効にしていないため、Capability を有効にしてある bannzai/poppo の App ID (`com.bannzai.poppo`) の macOS の開発用 profile (名前 `kingram issue-98 PCC probe (macOS dev)`) を作って使った

## 動かし方

```sh
# 余った Mac で、リポジトリの直下から (GUI ログインで起動した tmux サーバーの下で動かす。Keychain の証明書を読むため)
PCC_PROFILE=<profile のパス> PCC_IDENTITY=<証明書の SHA-1> bash tools/gut-post-comparison/build.sh out/GutPostComparison.app
./out/GutPostComparison.app/Contents/MacOS/gut-post-comparison pcc 3 Kingram/Resources/Master.json Kingram/Resources/SampleGutPosts.json tools/gut-post-comparison/requests.json out

```

`out/pcc-runs.json` に、実行ごとのかかった秒・下書き・残した数・捨てた本文・失敗の文が入る。

Claude の道と比べる実行 (`run-claude.sh` と `filter`) は、Claude の道をアプリとサーバーから消した (issue #154) ため消した。
