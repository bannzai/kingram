#!/usr/bin/env bash
# 起動した Simulator で、アプリの起動が速く済むようになるまで待つコマンド (issue #155)。
# 起動したばかりの Simulator では、アプリの起動に数分かかることがある (run 50447814337 で、Simulator の起動から 4 分ほどの間の
# 起動は 126 秒と 31 秒、その後は 1 秒)。その間に xcodebuild test を始めると、XCTest の決まった待ち (アプリの起動 60 秒・
# Accessibility の読み込み 70 秒) が切れて落ちる (run 50408514175 は、Simulator の起動から 3〜4 分後に始まった待ちが切れた)。
# 遅い理由は、3 CPU の runner を Simulator の中の処理が埋めているためという仮説で、確かめていない。
# Simulator に入っている「設定」のアプリを、動いていれば止めてから起動するのを繰り返し、成功した速い起動が続けて出たら終える。
#
# Usage: bash scripts/wait-for-simulator-app-launch.sh <Simulator の UDID>
# 環境変数 (テストで差し替える):
#   SIMCTL                       simctl を呼ぶコマンド (既定: xcrun simctl)
#   SIMULATOR_LAUNCH_MAX_SECONDS 待つ上限の秒数
#   SIMULATOR_LAUNCH_INTERVAL    試す間の秒数
# 出力: 試すごとに起動にかかった秒数と、起動の成否。上限まで速くならなかった時は GitHub Actions の warning
# exit code: 0 = 速くなった、または上限に達した (テストは進め、落ちた時の原因は classify-ui-test-failure.sh が見分ける) /
#            2 = 引数か環境変数の誤り (秒数が 0 以上の整数でない)
# 冪等性: 「設定」のアプリを起動して閉じるだけで、Simulator の状態を残さない。
# 時刻は date +%s で読む (テストは PATH の先頭に偽の date を置いて差し替える)。
set -u

if [ "$#" -ne 1 ]; then
  echo "Usage: bash scripts/wait-for-simulator-app-launch.sh <Simulator の UDID>" >&2
  exit 2
fi

simctl=${SIMCTL:-xcrun simctl}
# 計測した成功の run で、テストランナーの準備が速く済んだのは Simulator の起動から 5.5〜8.5 分後だった。それに余裕を持たせた 10 分。
# job の timeout (120 分) のうち、ほかの step が約 92 分を使うため、これより長くは待てない
max_seconds=${SIMULATOR_LAUNCH_MAX_SECONDS:-600}
# 起動が速くなってから気づくまでの遅れを 10 秒ほどに抑えつつ、上限の 600 秒の間に試す回数を 60 回以下にとどめる間隔
interval=${SIMULATOR_LAUNCH_INTERVAL:-10}
for seconds in "$max_seconds" "$interval"; do
  case "$seconds" in
    '' | *[!0-9]*)
      echo "SIMULATOR_LAUNCH_MAX_SECONDS と SIMULATOR_LAUNCH_INTERVAL は 0 以上の整数の秒数にする: ${seconds}" >&2
      exit 2
      ;;
  esac
done
# run 50408514175 の 1 回目で、遅い時の起動は 2 分半、速くなった後の起動は 2 秒だった。その間で、速い側に入る値
fast_seconds=5
# 1 回だけ速かったのが偶然でないことを確かめる回数
needed_fast_in_a_row=2

# simctl (第 2 引数以降) を、待つ上限の残りの秒数で打ち切って実行する。simctl が返らない時も上限を守るため。
# 残りが 0 以下の時も 1 秒は与える。macOS には timeout コマンドが無いため、OS に入っている perl の alarm で打ち切る。
# 打ち切った時は SIGALRM で終わり、0 以外の exit code を返す。
run_simctl_within_limit() {
  local remaining=$(( max_seconds - ($(date +%s) - started) ))
  [ "$remaining" -ge 1 ] || remaining=1
  perl -e 'alarm shift; exec @ARGV' "$remaining" $simctl "$@"
}

started=$(date +%s)
fast_in_a_row=0
# 上限の判定を起動の前の 1 か所にし、間隔の sleep が遅れて返っても、上限を過ぎてから次の起動を始めない
while [ $(( $(date +%s) - started )) -lt "$max_seconds" ]; do
  launch_started=$(date +%s)
  # 前の回で起動したままの「設定」を前面に出すだけで終わらないよう、動いていれば止めてから起動する
  if launch_output=$(run_simctl_within_limit launch --terminate-running-process "$1" com.apple.Preferences 2>&1); then
    launched=yes
  else
    launched=no
  fi
  launch_seconds=$(( $(date +%s) - launch_started ))
  run_simctl_within_limit terminate "$1" com.apple.Preferences > /dev/null 2>&1
  echo "アプリの起動にかかった秒数: ${launch_seconds} 起動の成否: ${launched} (Simulator の起動を待ち始めてから $(( $(date +%s) - started )) 秒)"
  [ "$launched" = yes ] || echo "$launch_output"
  # 起動に失敗した回は、すぐに返っても速い起動に数えない
  if [ "$launched" = yes ] && [ "$launch_seconds" -le "$fast_seconds" ]; then
    fast_in_a_row=$((fast_in_a_row + 1))
    if [ "$fast_in_a_row" -ge "$needed_fast_in_a_row" ]; then
      exit 0
    fi
  else
    fast_in_a_row=0
  fi
  remaining=$(( max_seconds - ($(date +%s) - started) ))
  if [ "$remaining" -gt 0 ]; then
    sleep $(( remaining < interval ? remaining : interval ))
  fi
done
echo "::warning::上限の ${max_seconds} 秒のうちに、Simulator のアプリの成功した速い起動が ${needed_fast_in_a_row} 回続かなかった。このままテストを始める"
exit 0
