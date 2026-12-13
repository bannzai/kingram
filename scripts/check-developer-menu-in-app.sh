#!/usr/bin/env bash
# 配布の workflow (.github/workflows/ios-deploy.yml) と CI (.github/workflows/ci.yml) が、ビルドしたアプリに開発者メニューが
# 入っているか・いないかを、配る前に確かめるコマンド。開発者メニューはコンパイル条件 DEVELOPER_MENU のあるビルドだけに入る
# (TestFlight の内部テスト用のビルドには入れ、App Store で配るビルドには入れない。documents/DIRECTION.md「決めたこと」の 2026-12-13 の行)。
# 開発者メニューを開くボタンの accessibilityIdentifier の文字列 (developer_menu_open) が、アプリの実行ファイルに入っているかで見分ける。
# この文字列は #if DEVELOPER_MENU の内側 (Kingram/Features/DeveloperMenu/DeveloperMenuScreen.swift) にしか無い。
#
# Usage:
#   bash scripts/check-developer-menu-in-app.sh present <.app のパス>
#     開発者メニューが入っていることを確かめる。
#   bash scripts/check-developer-menu-in-app.sh absent <.app のパス>
#     開発者メニューが入っていないことを確かめる。
# exit code: 0 = 期待どおり / 1 = 期待と違う・実行ファイルが無い / 2 = 引数の誤り
# 冪等性: 何も書かない。
set -u

if [ "$#" -ne 2 ] || { [ "$1" != "present" ] && [ "$1" != "absent" ]; }; then
  echo "Usage: bash scripts/check-developer-menu-in-app.sh present|absent <.app のパス>" >&2
  exit 2
fi

# .app の実行ファイルは、.app の名前から .app を除いた名前 (Kingram.app/Kingram)
executable="$2/$(basename "$2" .app)"
if [ ! -f "$executable" ]; then
  echo "::error::アプリの実行ファイルがありません: ${executable}" >&2
  exit 1
fi

# developer_menu_open は開発者メニューを開くボタンの accessibilityIdentifier。Swift は 16 バイト以上の文字列を実行ファイルの文字列の領域にそのまま置く
# (15 バイトまでは値の中に詰める) ため、19 バイトのこの文字列は実行ファイルの中に連続して残る
if grep -q -a -F "developer_menu_open" "$executable"; then
  found=present
else
  found=absent
fi

if [ "$found" != "$1" ]; then
  echo "::error::開発者メニューが入っているか (${found}) が、想定 (${1}) と違います: ${executable}" >&2
  exit 1
fi
echo "開発者メニュー: ${found} (${executable})"
