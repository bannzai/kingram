# 0005. iOS のビルドとテストは、GitHub の CI を待たずに作業用の Mac で走らせる

## Status

Accepted (2026-12-19)。[0001](0001-verify-on-external-machines.md) の Decision のうち、ビルドと単体テスト・UI テストの実行場所を改める

## Context

- 0001 (2026-12-05) は、agent が作業用の Mac でビルドとテストを動かさず、GitHub の CI (`.github/workflows/ci.yml` の `build-and-test`) で確かめると決めた。理由は作業用の Mac の負荷を避けること
- `build-and-test` は UI テストが長く、最後まで通った回は 102 分かかった (2026-12-19 の run 50454269627。06:26Z に起動し 08:08Z に終わった)
- 2026-12-19 の issue #154 の実装では、実装の commit が 12:04 (日本時間) までに終わった後、レビューの指摘を直すたびに CI を起動し直し、20:30 までに手動起動の 8 回のうち 7 回が次の直しで打ち切られた。待ちの大半が CI だった
- owner は 2026-12-16 に、全リポジトリの決まりとして、iOS のビルドとテストは作業用の Mac、家の予備の Mac の順に先に使うと決めていた (castle の ADR 0163。GitHub の macOS の runner の割り当て待ちで作業が止まっていたため)。このリポジトリの AGENTS.md は 0001 のままで、agent は 0001 に従い続けていた
- owner は 2026-12-19 に、この待ちの報告を読んで「次の直しからは、この作業用の Mac のテストの結果でマージする」と答えた ( https://github.com/bannzai/kingram/issues/154#issuecomment-7866227400 )

## Decision

- agent は、iOS のビルドと単体テスト・UI テストを、GitHub の CI を待たずに、verify skill の「実行場所の判定」が出す実行先 (作業用の Mac が空いていればその Mac、次に家の予備の Mac) で走らせる
- マージの前の検査は、CI の手動起動か、同じテストを通した記録で通す。記録が数えられる条件 (実行を始める時間帯を含む) は、castle の setup-ci skill の `references/ci-design.md` の 12 が決め、このリポジトリでは変えない
- Simulator を操作しながらの確認とブラウザでの確認は、0001 のまま外部マシンで行う
- 審査用のビルドと TestFlight への配布は、今までどおり GitHub の workflow (`ios-deploy.yml`) で行う

## Consequences

- 直しのたびの約 100 分の待ちが無くなる。作業用の Mac でテストを走らせた時の所要時間は、この記録の時点で測っていない
- 作業用の Mac の負荷が増える。始める前の空きの確認と待機は verify skill の手順に従う
- main への push で動く CI は残り、マージの後に 1 回流れる
