#!/usr/bin/env bash
# 起動した Simulator で、アプリの起動が速く済むようになるまで待つコマンド (issue #155)。
# 起動したばかりの Simulator では、Simulator の中の初回の処理で CPU が埋まり (run 50441121248・50444553810 の計測で、
# 3 CPU の runner の load average が 500 を超えた)、アプリの起動が数分かかることがある。その間に xcodebuild test を始めると、
# XCTest の決まった待ち (アプリの起動 60 秒・Accessibility の読み込み 70 秒) が切れて落ちる (run 50408514175)。
# Simulator に入っている「設定」のアプリを起動して閉じるのを繰り返し、速い起動が続けて出たら終える。
#
# Usage: bash scripts/wait-for-simulator-app-launch.sh <Simulator の UDID>
# 環境変数 (テストで差し替える):
#   SIMCTL                       simctl を呼ぶコマンド (既定: xcrun simctl)
#   SIMULATOR_LAUNCH_MAX_SECONDS 待つ上限の秒数
#   SIMULATOR_LAUNCH_INTERVAL    試す間の秒数
# 出力: 試すごとに起動にかかった秒数。上限まで速くならなかった時は GitHub Actions の warning
# exit code: 0 = 速くなった、または上限に達した (テストは進め、落ちた時の原因は classify-ui-test-failure.sh が見分ける) /
#            2 = 引数の誤り
# 冪等性: 「設定」のアプリを起動して閉じるだけで、Simulator の状態を残さない。
set -u

if [ "$#" -ne 1 ]; then
  echo "Usage: bash scripts/wait-for-simulator-app-launch.sh <Simulator の UDID>" >&2
  exit 2
fi

simctl=${SIMCTL:-xcrun simctl}
# 計測した成功の run で、テストランナーの準備が速く済んだのは Simulator の起動から 5.5〜8.5 分後だった。それに余裕を持たせた 10 分。
# job の timeout (120 分) のうち、ほかの step が約 92 分を使うため、これより長くは待てない
max_seconds=${SIMULATOR_LAUNCH_MAX_SECONDS:-600}
# 試す回数が上限の間に 30 回ほどになる間隔
interval=${SIMULATOR_LAUNCH_INTERVAL:-10}
# run 50408514175 の 1 回目で、遅い時の起動は 2 分半、速くなった後の起動は 2 秒だった。その間で、速い側に入る値
fast_seconds=5
# 1 回だけ速かったのが偶然でないことを確かめる回数
needed_fast_in_a_row=2

started=$(date +%s)
fast_in_a_row=0
while true; do
  launch_started=$(date +%s)
  $simctl launch "$1" com.apple.Preferences > /dev/null 2>&1
  launch_seconds=$(( $(date +%s) - launch_started ))
  $simctl terminate "$1" com.apple.Preferences > /dev/null 2>&1
  echo "アプリの起動にかかった秒数: ${launch_seconds} (Simulator の起動を待ち始めてから $(( $(date +%s) - started )) 秒)"
  if [ "$launch_seconds" -le "$fast_seconds" ]; then
    fast_in_a_row=$((fast_in_a_row + 1))
    if [ "$fast_in_a_row" -ge "$needed_fast_in_a_row" ]; then
      exit 0
    fi
  else
    fast_in_a_row=0
  fi
  if [ $(( $(date +%s) - started )) -ge "$max_seconds" ]; then
    echo "::warning::${max_seconds} 秒待っても Simulator のアプリの起動が速くならなかった。このままテストを始める"
    exit 0
  fi
  sleep "$interval"
done
