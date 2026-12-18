#!/usr/bin/env bash
# 配布の workflow (.github/workflows/ios-deploy.yml) と CI (.github/workflows/ci.yml) が、ビルドしたアプリに開発者メニューが
# 入っているか・いないかを、配る前に確かめるコマンド。開発者メニューはコンパイル条件 DEVELOPER_MENU のあるビルドだけに入る
# (TestFlight の内部テスト用のビルドには入れ、App Store で配るビルドには入れない。documents/DIRECTION.md「決めたこと」の 2026-12-13 の行)。
# 次の文字列が、アプリの実行ファイルに入っているかで見分ける。
# - developer_menu_open: 開発者メニューを開くボタンの accessibilityIdentifier。#if DEVELOPER_MENU の内側
#   (Kingram/Features/DeveloperMenu/DeveloperMenuScreen.swift) にしか無い
# - generateGutPosts: Claude に投稿を作らせる callable の名前。#if DEVELOPER_MENU の内側
#   (Kingram/Server/FirebaseKingramServer.swift) にしか無い。App Store で配るビルドが Claude を呼ばないことを確かめる (issue #147)
# - analyzeMealPhoto: 写真を Claude に送る callable の名前。外した機能のため、どちらの構成にも入っていないことを確かめる (issue #147)
#
# Usage:
#   bash scripts/check-developer-menu-in-app.sh present <.app のパス>
#     開発者メニューと generateGutPosts が入っていて、analyzeMealPhoto が入っていないことを確かめる。
#   bash scripts/check-developer-menu-in-app.sh absent <.app のパス>
#     開発者メニューも generateGutPosts も analyzeMealPhoto も入っていないことを確かめる。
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

status=0
# 文字列 (第 1 引数) が実行ファイルに入っているか (present・absent) が想定 (第 2 引数) と同じことを確かめ、違えば status を 1 にする。
# Swift は 16 バイト以上の文字列を実行ファイルの文字列の領域にそのまま置く (15 バイトまでは値の中に詰める) ため、
# 16 バイト以上のこれらの文字列は実行ファイルの中に連続して残る
check_marker() {
  local found=absent
  if grep -q -a -F "$1" "$executable"; then
    found=present
  fi
  if [ "$found" != "$2" ]; then
    echo "::error::${1} が入っているか (${found}) が、想定 (${2}) と違います: ${executable}" >&2
    status=1
    return
  fi
  echo "${1}: ${found} (${executable})"
}

check_marker developer_menu_open "$1"
check_marker generateGutPosts "$1"
check_marker analyzeMealPhoto absent
exit "$status"
