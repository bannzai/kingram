# 0001. ビルドと動作確認は外部マシンで行い、作業用の Mac で動かさない

## Status

Accepted。Decision のうち、ビルドと単体テスト・UI テストを GitHub の CI で行う部分は [0005](0005-run-ios-build-and-tests-on-local-mac.md) で改めた (Simulator を操作しながらの確認とブラウザでの確認は、この記録のまま)

## Context

- owner の作業用の Mac では複数のプロダクトの agent が並列に動いていて、xcodebuild・iOS Simulator・ブラウザを agent が起動すると Mac の負荷になる
- owner の指示 (2026-12-05、立ち上げの依頼): 「ビルド・simulator・ブラウザの動作確認は外部マシン (public repo は simtunnel / GitHub Actions、private repo は Devin) に頼り、このマシンの負荷を避ける方針を検証方法に記載する」
- リポジトリは public で、GitHub-hosted の macOS runner を無料で使える
- simtunnel (GitHub Actions の macOS runner 上のリモート iOS Simulator) と webtunnel (Linux runner 上の Chromium) のセッションは Tailscale の OIDC 認証を使い、呼び出す側のリポジトリに Secrets (`TS_OIDC_CLIENT_ID`・`TS_OIDC_AUDIENCE`) が要る (bannzai/simtunnel と bannzai/webtunnel の PROJECT.md「各アプリ repo での実行（reusable workflow）」)

## Decision

- agent は、このリポジトリのビルド・テスト・Simulator・ブラウザでの動作確認を外部マシンで行う。作業用の Mac で xcodebuild・Simulator・ブラウザを起動しない
- リポジトリが public の間は GitHub Actions・simtunnel・webtunnel を使う
  - ビルドと単体テスト・UI テスト: PR の CI (`.github/workflows/ci.yml`、runner は `macos-26`)
  - 画面の見た目: UI テストが添付したスクリーンショットを CI の artifact から取り出して見る
  - 画面を操作しながらの確認: simtunnel (`.github/workflows/simulator-session.yml`)
  - 公開サイト (`docs/`) と `documents/design/` の HTML の確認: webtunnel (`.github/workflows/browser-session.yml`)
  - Secrets が登録されていない間は simtunnel と webtunnel を使えないため、その間は UI テストとスクリーンショットで確かめる
- リポジトリが private に変わったら Devin の macOS セッションを使う (GitHub-hosted の macOS runner は private では有料のため)
- Makefile のビルド・起動の target (`make`、`make install-device` 等) は、owner が手元で触るための入口として残す

## Consequences

- 作業用の Mac の負荷が増えない。確認のたびに push と CI の待ち時間がかかる
- simtunnel のセッションは macOS runner の並列の枠を CI と共有する。確認が終わったらセッションを閉じる
- 到達しにくい状態 (1 週間分の記録がある状態等) は、外部マシンで手で作ると時間がかかるため、開発者メニューの見本の記録で作る
