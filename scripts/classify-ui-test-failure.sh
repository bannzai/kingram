#!/usr/bin/env bash
# CI (.github/workflows/ci.yml の「App Store のスクリーンショットを撮る」) で xcodebuild test が落ちた時に、
# 原因が CI の実行マシン (runner) の側か、テストの側かを、xcodebuild の出力から見分けるコマンド (issue #155)。
#
# runner の側とみなすのは、テストの中身に入る前に XCTest の決まった待ち時間が切れた、次の 2 つの出力だけ
# (どちらも https://github.com/bannzai/kingram/actions/runs/50408514175 で実際に出た文言):
# - "Timed out while launching application via Xcode": アプリの起動を Xcode に頼んだ待ち (60 秒) が切れた
# - "operation never finished bootstrapping": テストランナーが準備中に落ちた (Accessibility を読み込む待ち (70 秒) が切れて止められた時にも出る)
# テストの失敗 (": error: " の行) に、この 2 つ以外のものが 1 つでもあれば、テストの側とみなす。
#
# Usage: bash scripts/classify-ui-test-failure.sh <xcodebuild の出力を保存したファイル>
# 出力 (標準出力に 1 語):
#   runner  = runner の側の待ちだけで落ちた
#   test    = テストの側の失敗がある
#   unknown = どちらの印も無い (ビルドの失敗など)
# exit code: 0 = 見分けた (unknown を含む) / 2 = 引数の誤り・ファイルが無い
# 冪等性: 何も書かない。
set -u

if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
  echo "Usage: bash scripts/classify-ui-test-failure.sh <xcodebuild の出力を保存したファイル>" >&2
  exit 2
fi

runner_pattern='Timed out while launching application via Xcode|operation never finished bootstrapping'

if grep -E ': error: ' "$1" | grep -qvE "$runner_pattern"; then
  echo test
elif grep -qE "$runner_pattern" "$1"; then
  echo runner
else
  echo unknown
fi
