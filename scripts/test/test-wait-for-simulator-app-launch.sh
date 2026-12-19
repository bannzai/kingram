#!/usr/bin/env bash
# scripts/wait-for-simulator-app-launch.sh が、成功したアプリの起動が続けて速くなった時に終わり、遅いままなら上限で終わることを確かめる。
# simctl・date・sleep を偽物に差し替え、実際には待たずに時刻だけを進める (実際の sleep の秒数を整数の秒で測ると、秒の境目で結果が揺れるため)。
# Usage: bash scripts/test/test-wait-for-simulator-app-launch.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../wait-for-simulator-app-launch.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

pass=0
fail=0

# 偽の date。$work/now の秒数を返す。
cat > "$work/bin/date" <<EOF
#!/usr/bin/env bash
cat "$work/now"
EOF
# 偽の simctl。呼ばれた引数を $work/calls に残す。launch のたびに $work/launches の先頭の行 ("<秒数>"・"<秒数>:fail"・"<秒数>:hang") を取り出し、
# その秒数だけ $work/now を進め、":fail" の時は exit 1 で返し、":hang" の時は返らない simctl として 30 秒 (実際の時間) 止まる。行が尽きた後は 0 秒で成功する。
cat > "$work/fake-simctl" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$work/calls"
if [ "\$1" = launch ]; then
  line=\$(head -n 1 "$work/launches")
  sed -i.bak 1d "$work/launches"
  echo \$(( \$(cat "$work/now") + \${line%%:*} )) > "$work/now"
  [ "\${line#*:}" != fail ] || { echo "An error was encountered processing the command"; exit 1; }
  [ "\${line#*:}" != hang ] || exec /bin/sleep 30
fi
exit 0
EOF
# 偽の sleep。待つ秒数に $work/sleep_extra の秒数 (sleep から遅れて返る分) を足して $work/now を進める。
cat > "$work/bin/sleep" <<EOF
#!/usr/bin/env bash
echo \$(( \$(cat "$work/now") + \$1 + \$(cat "$work/sleep_extra") )) > "$work/now"
EOF
chmod +x "$work/bin/date" "$work/bin/sleep" "$work/fake-simctl"

# 起動の並び (第 2 引数、空白区切り) で待たせ、launch の回数 (第 3 引数) と出力に含む文言 (第 4 引数、空なら確かめない) を確かめる。
assert_wait() {
  local description="$1" launches="$2" expected_launches="$3" expected_text="$4"
  : > "$work/calls"
  echo 1000 > "$work/now"
  echo "${SLEEP_EXTRA:-0}" > "$work/sleep_extra"
  printf '%s\n' $launches > "$work/launches"
  local output status count
  output=$(PATH="$work/bin:$PATH" SIMCTL="$work/fake-simctl" SIMULATOR_LAUNCH_MAX_SECONDS="${MAX_SECONDS:-600}" \
    SIMULATOR_LAUNCH_INTERVAL="${INTERVAL:-0}" bash "$script" SIM-UDID 2>&1)
  status=$?
  count=$(grep -c '^launch --terminate-running-process SIM-UDID com.apple.Preferences$' "$work/calls")
  if [ "$status" -eq 0 ] && [ "$count" -eq "$expected_launches" ] \
    && { [ -z "$expected_text" ] || printf '%s' "$output" | grep -qF -- "$expected_text"; }; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (exit ${status}, launch ${count} 回, 想定 ${expected_launches} 回)"
    printf '%s\n' "$output"
    fail=$((fail + 1))
  fi
}

assert_wait "最初から速い起動が 2 回続けば 2 回で終わる" "0 0" 2 "アプリの起動にかかった秒数: 0 起動の成否: yes"
assert_wait "遅い起動の後に速い起動が 2 回続いた所で終わる" "126 31 1 1" 4 "アプリの起動にかかった秒数: 126"
assert_wait "速い起動の間に遅い起動が挟まると数え直す" "1 6 1 1" 4 ""
assert_wait "起動にちょうど 5 秒かかった時は速い側に数える" "5 5" 2 ""
assert_wait "起動に 6 秒かかった時は遅い側に数える" "6 6 1 1" 4 ""
assert_wait "すぐに返っても起動に失敗した回は速い側に数えない" "0:fail 0:fail 1 1" 4 "起動の成否: no"
assert_wait "成功した速い起動の間に失敗が挟まると数え直す" "1 0:fail 1 1" 4 "An error was encountered"
MAX_SECONDS=10 assert_wait "遅いままなら上限の秒数で warning を出して終わる" "6 6 6 6" 2 "::warning::上限の 10 秒のうちに"
hang_started=$(/bin/date +%s)
MAX_SECONDS=2 assert_wait "simctl が返らない時も上限の秒数で打ち切って warning を出して終わる" "2:hang" 1 "::warning::上限の 2 秒のうちに"
# 偽の simctl は 30 秒止まるため、打ち切らない実装では 30 秒を超える。打ち切れば上限の 2 秒と terminate の 1 秒の後に終わる。その間で、起動の遅い CI でも収まる値
if [ $(( $(/bin/date +%s) - hang_started )) -lt 15 ]; then
  echo "PASS: 返らない simctl を、止まりきる前に打ち切った"
  pass=$((pass + 1))
else
  echo "FAIL: 返らない simctl を打ち切らず、$(( $(/bin/date +%s) - hang_started )) 秒かかった"
  fail=$((fail + 1))
fi
MAX_SECONDS=10 assert_wait "失敗が続くなら上限の秒数で warning を出して終わる" "4:fail 4:fail 4:fail 4:fail" 3 "::warning::上限の 10 秒のうちに"
MAX_SECONDS=10 INTERVAL=3 assert_wait "上限までの残りが間隔より短ければ、残りだけ待って次の起動を始めずに warning を出して終わる" "8 8" 1 "::warning::上限の 10 秒のうちに"
MAX_SECONDS=10 INTERVAL=3 assert_wait "上限までの残りが間隔と同じなら、待った後の上限ちょうどに次の起動を始めない" "7 7" 1 "::warning::上限の 10 秒のうちに"
MAX_SECONDS=10 INTERVAL=3 SLEEP_EXTRA=2 assert_wait "sleep が遅れて返り上限を過ぎた時は、次の起動を始めない" "6 6" 1 "::warning::上限の 10 秒のうちに"
MAX_SECONDS=10 INTERVAL=3 assert_wait "上限までの残りが間隔より長ければ、待って次の起動を試す" "6 6" 2 "::warning::上限の 10 秒のうちに"

if grep -q '^terminate SIM-UDID com.apple.Preferences$' "$work/calls"; then
  echo "PASS: 起動した「設定」のアプリを閉じる"
  pass=$((pass + 1))
else
  echo "FAIL: 起動した「設定」のアプリを閉じていない"
  fail=$((fail + 1))
fi

bash "$script" > /dev/null 2>&1
if [ "$?" -eq 2 ]; then
  echo "PASS: UDID の無い呼び出しを引数の誤りとして止める"
  pass=$((pass + 1))
else
  echo "FAIL: UDID の無い呼び出しを引数の誤りとして止めていない"
  fail=$((fail + 1))
fi

for bad in "SIMULATOR_LAUNCH_INTERVAL=abc" "SIMULATOR_LAUNCH_INTERVAL=0.5" "SIMULATOR_LAUNCH_MAX_SECONDS=10s" "SIMULATOR_LAUNCH_MAX_SECONDS=-1"; do
  env "$bad" PATH="$work/bin:$PATH" SIMCTL="$work/fake-simctl" bash "$script" SIM-UDID > /dev/null 2>&1
  if [ "$?" -eq 2 ]; then
    echo "PASS: 整数でない秒数 (${bad}) を環境変数の誤りとして止める"
    pass=$((pass + 1))
  else
    echo "FAIL: 整数でない秒数 (${bad}) を止めていない"
    fail=$((fail + 1))
  fi
done
echo 1000 > "$work/now"
SIMULATOR_LAUNCH_INTERVAL=0 SIMULATOR_LAUNCH_MAX_SECONDS=1 PATH="$work/bin:$PATH" SIMCTL="$work/fake-simctl" bash "$script" SIM-UDID > /dev/null 2>&1
if [ "$?" -eq 0 ]; then
  echo "PASS: 0 以上の整数の秒数 (間隔 0) は通す"
  pass=$((pass + 1))
else
  echo "FAIL: 0 以上の整数の秒数 (間隔 0) を止めた"
  fail=$((fail + 1))
fi

echo "PASS: ${pass} / FAIL: ${fail}"
[ "$fail" -eq 0 ]
