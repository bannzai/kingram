# 0006. Claude の道をアプリとサーバーから消す

## Status

Accepted。`documents/adr/0004-private-cloud-compute-for-app-store-build.md` のうち、開発者メニューに Claude の道を残すこと・サーバーの関数 `generateGutPosts` と `analyzeMealPhoto` を消さずに残すこと・Claude の呼び出しの上限を残すことを置き換える。`documents/adr/0003-firebase-server-for-ai.md` の「AI」(Claude の API を Functions から呼ぶ) も置き換える。

## Context

- 0004 で App Store で配るビルドは Claude を呼ばなくなったが、開発者メニューのあるビルド (DEBUG と TestFlight の内部テスト版) の Claude の道と、本番の Firebase の `generateGutPosts` (投稿の生成)・`analyzeMealPhoto` (写真の解析) は残していた。本番のログでは、2026-12-17 にも `generateGutPosts` が Claude の答えを返していた
- owner は「PCC 以外の AI は使っていないし、アプリのコード上にも残っていない。API キーも無い。呼べる経路も残っていない」で合っているかを確かめ、残っていると知らせると「全部消す」と答えた (2026-12-20。issue #154 の Reply Browser の返信)。開発者メニューで TestFlight 版と Private Cloud Compute の投稿を読み比べることはできなくなると知らせた上での答え

## Decision

| 項目 | 決定 |
| --- | --- |
| アプリ | 開発者メニューの投稿を作るモデルの選択、Claude の道 (`ServerGutPostGenerator`・`KingramServer.generateGutPosts`)、Claude に送る許可 (`gutPostByClaude`) と「このアプリについて」の切り替えを消す。投稿は Private Cloud Compute だけで作る |
| サーバー | `generateGutPosts`・`analyzeMealPhoto` と、Claude を呼ぶコード (`anthropic.ts`・`claude.ts`・`meal_photo.ts`)、Claude の呼び出しの回数の予約、`@anthropic-ai/sdk` の依存を消し、本番の 2 関数も消す |
| 残すもの | 1 日の回数を全削除しても数え続ける仕組み (`functions/src/daily_counts.ts`。コレクション名 `aiDailyCounts` は本番の文書と TTL の設定があるため変えない)、端末が作った投稿の検査 (`keepAllowedGutPosts`)、1 人 1 日に受け取る投稿の数 80 件、Functions の実行のサービスアカウント (動かしている関数の実行の主体を変えないため) |
| 配る前の検査 | `scripts/check-developer-menu-in-app.sh` は、どちらの構成でも `generateGutPosts` と `analyzeMealPhoto` が実行ファイルに無いことを確かめる |
| 比べる実行 | `tools/gut-post-comparison` の Claude の道 (`run-claude.sh` と `filter`) を消し、Private Cloud Compute で作る実行だけを残す (録った下書きを UI テストが使うため) |

## Consequences

- アプリにも本番のサーバーにも Claude を呼ぶ経路が無くなり、Claude の API の費用は 0 になる
- 前に TestFlight に配ったビルドで Claude の道を選んでいた端末は、投稿を作れず同梱の見本の投稿を出す
- Anthropic 側の Workload Identity Federation の設定 (Functions のサービスアカウントを受け入れる設定) は Anthropic の Console にあり、このリポジトリからは消せない。消すのは owner の操作
