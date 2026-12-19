#!/usr/bin/env bash
# CI (.github/workflows/ci.yml の「App Store のスクリーンショットを撮る」) で xcodebuild test が落ちた時に、
# 原因が CI の実行マシン (runner) の側か、テストの側かを、xcodebuild の出力から見分けるコマンド (issue #155)。
#
# runner の側とみなすのは、テストの中身に入る前に XCTest の決まった待ち時間が切れた、次の 2 つの出力だけ
# (どちらも https://github.com/bannzai/kingram/actions/runs/50408514175 で実際に出た文言):
# - "Timed out while launching application via Xcode": アプリの起動を Xcode に頼んだ待ち (60 秒) が切れた
# - "operation never finished bootstrapping" と "handleStalledWait" が同じ行にある: テストランナーが準備中に XCTest の待ち
#   (Accessibility の読み込みの 70 秒) が切れて止められた。準備中に落ちた理由がほかの時 (テストの bundle が読めない等) は当てない
# テストの失敗 (XCTest が出す "<ファイル>.swift:<行>: error: -[<クラス> <テスト>]" の行) に、起動の待ちの切れ以外のものが
# 1 つでもあれば、テストの側とみなす。コンパイルの失敗 ("<ファイル>.swift:<行>:<列>: error:") と xcodebuild の設定の誤りは、どちらでもない。
#
# Usage: bash scripts/classify-ui-test-failure.sh <xcodebuild の出力を保存したファイル>
# 出力 (標準出力に 1 語):
#   runner  = runner の側の待ちだけで落ちた
#   test    = テストの側の失敗がある
#   unknown = どちらの印も無い (ビルドの失敗・xcodebuild の設定の誤りなど)
# exit code: 0 = 見分けた (unknown を含む) / 2 = 引数の誤り・ファイルが無い
# 冪等性: 何も書かない。
set -u

if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
  echo "Usage: bash scripts/classify-ui-test-failure.sh <xcodebuild の出力を保存したファイル>" >&2
  exit 2
fi

launch_timeout='Timed out while launching application via Xcode'

if grep -E '\.swift:[0-9]+: error: -\[' "$1" | grep -qv "$launch_timeout"; then
  echo test
elif grep -q "$launch_timeout" "$1" || grep 'operation never finished bootstrapping' "$1" | grep -q 'handleStalledWait'; then
  echo runner
else
  echo unknown
fi
