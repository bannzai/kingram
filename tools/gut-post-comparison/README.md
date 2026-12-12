# 菌の投稿の 2 つの道を比べる実行

同じ見本の記録 (`requests.json`) から、Private Cloud Compute (PCC) の道と Claude の道 (本番のサーバーと同じモデル・指示・答えの形) で菌の投稿を作り、
アプリと同じ残す判定 (`Kingram/GutPost/LanguageModelGutPostSource.swift` の `allowedGutPosts`) を当てて JSON に書く (https://github.com/bannzai/kingram/issues/98 )。

PCC は GitHub Actions の macOS の runner (仮想マシン) では動かないため、余った Mac (`bannzai-mbp-3`。macOS 27 と Xcode 27) で動かす。

## 前提

- PCC の entitlement (`com.apple.developer.private-cloud-compute`) を Capability で有効にした App ID の、macOS の開発用 provisioning profile と、その profile に入っている Apple Development の証明書 (動かす Mac の Keychain にあるもの)。署名の無い実行ファイルは `ModelManagerError Code=1046` で、profile の無い ad hoc の署名で entitlement を付けると起動の時に止められる (issue #98 の実測)
- Claude の道 (`run-claude.sh`) は、`claude` の CLI と、呼び出しごとの usage を記録する `~/.claude/skills/_shared/scripts/llm_usage.py` (bannzai/castle の skill の共通ヘルパー) を使う
- 2026-12-12 の実行では、kingram の App ID で Capability を有効にしていないため、Capability を有効にしてある bannzai/poppo の App ID (`com.bannzai.poppo`) の macOS の開発用 profile (名前 `kingram issue-98 PCC probe (macOS dev)`) を作って使った

## 動かし方

```sh
# 余った Mac で、リポジトリの直下から (GUI ログインで起動した tmux サーバーの下で動かす。Keychain の証明書を読むため)
PCC_PROFILE=<profile のパス> PCC_IDENTITY=<証明書の SHA-1> bash tools/gut-post-comparison/build.sh out/GutPostComparison.app
./out/GutPostComparison.app/Contents/MacOS/gut-post-comparison pcc 3 Kingram/Resources/Master.json Kingram/Resources/SampleGutPosts.json tools/gut-post-comparison/requests.json out

# out を作業用の Mac に持ってきて、Claude の道を同じ指示の文・記録の文で動かす
bash tools/gut-post-comparison/run-claude.sh out 3

# Claude の道の答えに同じ残す判定を当てる (余った Mac で)
./out/GutPostComparison.app/Contents/MacOS/gut-post-comparison filter out/claude-answers.json Kingram/Resources/Master.json Kingram/Resources/SampleGutPosts.json tools/gut-post-comparison/requests.json out
```

`out/pcc-runs.json` と `out/claude-runs.json` に、実行ごとのかかった秒・下書き・残した数・捨てた本文・失敗の文が入る。
