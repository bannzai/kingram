#!/usr/bin/env bash
# scripts/check-developer-menu-in-app.sh が、アプリの実行ファイルに開発者メニュー・Claude の投稿の callable・写真の callable の印があるか無いかを、想定と違う時だけ止めることを確かめる。
# Usage: bash scripts/test/test-check-developer-menu-in-app.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../check-developer-menu-in-app.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

# 実行したコマンド (第 3 引数以降) の exit code が、想定した exit code (第 2 引数) と同じことを確かめる。
assert_exit() {
  local description="$1" expected="$2"
  shift 2
  "$@" >/dev/null 2>&1
  local actual=$?
  if [ "$actual" -eq "$expected" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (exit ${actual}, 想定 ${expected})"
    fail=$((fail + 1))
  fi
}

# 中身 (第 2 引数) をバイナリの前後で挟んだ実行ファイルを持つ .app (第 1 引数のディレクトリ) を作る。
make_app() {
  mkdir -p "$1"
  { printf '\000\001\177ELF'; printf '%s' "$2"; printf '\000\377\000'; } > "$1/$(basename "$1" .app)"
}

make_app "$work/WithMenu.app" "x developer_menu_open generateGutPosts y"
make_app "$work/WithoutMenu.app" "x developer_menu_count_meals submitGutPosts y"
make_app "$work/SimilarMarker.app" "developer_menu_ope developer-menu-open generateGutPost analyzeMealPhot x"
make_app "$work/MenuWithoutClaude.app" "x developer_menu_open y"
make_app "$work/ClaudeWithoutMenu.app" "x generateGutPosts y"
make_app "$work/WithMenuAndMealPhoto.app" "x developer_menu_open generateGutPosts analyzeMealPhoto y"
make_app "$work/WithoutMenuWithMealPhoto.app" "x analyzeMealPhoto y"
mkdir -p "$work/Empty.app"

assert_exit "開発者メニューと Claude の投稿の callable がある実行ファイルを present で通す" 0 bash "$script" present "$work/WithMenu.app"
assert_exit "開発者メニューと Claude の投稿の callable がある実行ファイルを absent で止める" 1 bash "$script" absent "$work/WithMenu.app"
assert_exit "ほかの開発者メニューの ID と端末の投稿を送る callable だけがある実行ファイルを absent で通す" 0 bash "$script" absent "$work/WithoutMenu.app"
assert_exit "ほかの開発者メニューの ID と端末の投稿を送る callable だけがある実行ファイルを present で止める" 1 bash "$script" present "$work/WithoutMenu.app"
assert_exit "印に似ているが違う文字列だけの実行ファイルを absent で通す" 0 bash "$script" absent "$work/SimilarMarker.app"
assert_exit "印に似ているが違う文字列だけの実行ファイルを present で止める" 1 bash "$script" present "$work/SimilarMarker.app"
assert_exit "開発者メニューがあり Claude の投稿の callable が無い実行ファイルを present で止める" 1 bash "$script" present "$work/MenuWithoutClaude.app"
assert_exit "開発者メニューが無く Claude の投稿の callable がある実行ファイルを absent で止める (App Store で配るビルドが Claude を呼べる)" 1 bash "$script" absent "$work/ClaudeWithoutMenu.app"
assert_exit "写真の callable がある実行ファイルを present でも止める" 1 bash "$script" present "$work/WithMenuAndMealPhoto.app"
assert_exit "写真の callable がある実行ファイルを absent でも止める" 1 bash "$script" absent "$work/WithoutMenuWithMealPhoto.app"
assert_exit "実行ファイルの無い .app を absent でも止める (無いことを印が無いと取り違えない)" 1 bash "$script" absent "$work/Empty.app"
assert_exit "present・absent 以外の指定を引数の誤りとして止める" 2 bash "$script" missing "$work/WithMenu.app"
assert_exit "引数の足りない呼び出しを引数の誤りとして止める" 2 bash "$script" present

echo "PASS: ${pass} / FAIL: ${fail}"
[ "$fail" -eq 0 ]
