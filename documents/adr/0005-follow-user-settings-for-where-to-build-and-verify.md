# 0005. ビルドと動作確認をどのマシンで行うかは、このリポジトリで決めず、ユーザー設定に従う

## Status

Accepted (2026-12-19)。[0001](0001-verify-on-external-machines.md) を置き換える

## Context

- 0001 (2026-12-05) は、agent が作業用の Mac でビルド・テスト・Simulator・ブラウザを動かさず、GitHub の CI・simtunnel・webtunnel で確かめると決めた。理由は作業用の Mac の負荷を避けること
- owner は 2026-12-16 に、全リポジトリの決まり (ユーザー設定) として、iOS の動作確認とビルド・テストは作業用の Mac、家の予備の Mac の順に先に使うと決めた (castle の ADR 0163。GitHub の macOS の runner の割り当て待ちで作業が止まっていたため)。このリポジトリの AGENTS.md は 0001 のままで、agent は 0001 に従い続けていた
- CI の `build-and-test` は UI テストが長く、最後まで通った回は 102 分かかった (2026-12-19 の run 50454269627)。2026-12-19 の issue #154 の実装では、実装の commit が 12:04 (日本時間) までに終わった後、レビューの指摘を直すたびに CI を起動し直し、20:30 までに手動起動の 8 回のうち 7 回が次の直しで打ち切られた
- owner は 2026-12-19 に、この待ちの報告を読んで「次の直しからは、この作業用の Mac のテストの結果でマージする」( https://github.com/bannzai/kingram/issues/154#issuecomment-7866227400 )、続けて「各リポジトリで、ユーザー設定と違うmacOSのポリシーが書いてある場合は削除。特別な理由がある場合はそのまま」「このリポジトリでもユーザー設定を優先すること」と答えた (Reply Browser の返信。全文は PR #160 のコメント)

## Decision

- ビルド・テスト・Simulator・ブラウザをどのマシンで動かすかを、このリポジトリの文書で決めない。ユーザー設定 (`~/.claude/CLAUDE.md`、verify skill の「実行場所の判定」、ios-simulator skill の Phase 1) に従う
- AGENTS.md の「検証方法」には、このリポジトリに固有の入口 (CI の workflow・simtunnel と webtunnel の caller workflow・セッション名・開発者メニュー・UI テストのスクリーンショットの取り出し方) だけを書く
- 審査用のビルドと TestFlight への配布は、今までどおり GitHub の workflow (`ios-deploy.yml`) で行う

## Consequences

- ユーザー設定が変わった時に、このリポジトリの文書を直さなくても新しい決まりが効く
- 作業用の Mac でビルドとテストを走らせるため、その Mac の負荷が増える。始める前の空きの確認と待機は、ユーザー設定の手順に従う
- 作業用の Mac でテストを走らせた時の所要時間は、この記録の時点で測っていない
