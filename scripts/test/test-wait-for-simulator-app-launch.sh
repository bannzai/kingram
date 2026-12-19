#!/usr/bin/env bash
# scripts/wait-for-simulator-app-launch.sh が、アプリの起動が続けて速くなった時に終わり、遅いままなら上限で終わることを確かめる。
# simctl を、決めた秒数だけ起動にかかる偽物に差し替える。
# Usage: bash scripts/test/test-wait-for-simulator-app-launch.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../wait-for-simulator-app-launch.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

# 偽物の simctl。launch のたびに $work/durations の先頭の行の秒数だけ待ってその行を消し、呼ばれた引数を $work/calls に残す。
cat > "$work/fake-simctl" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$work/calls"
if [ "\$1" = launch ]; then
  seconds=\$(head -n 1 "$work/durations")
  sed -i.bak 1d "$work/durations"
  sleep "\${seconds:-0}"
fi
EOF
chmod +x "$work/fake-simctl"

# 起動にかかる秒数の並び (第 2 引数、空白区切り) で待たせ、launch の回数 (第 3 引数) と出力に含む文言 (第 4 引数、空なら確かめない) を確かめる。
assert_wait() {
  local description="$1" durations="$2" expected_launches="$3" expected_text="$4"
  : > "$work/calls"
  printf '%s\n' $durations > "$work/durations"
  local output status launches
  output=$(SIMCTL="$work/fake-simctl" SIMULATOR_LAUNCH_MAX_SECONDS="${MAX_SECONDS:-600}" SIMULATOR_LAUNCH_INTERVAL=0 \
    bash "$script" SIM-UDID 2>&1)
  status=$?
  launches=$(grep -c '^launch SIM-UDID com.apple.Preferences$' "$work/calls")
  if [ "$status" -eq 0 ] && [ "$launches" -eq "$expected_launches" ] \
    && { [ -z "$expected_text" ] || printf '%s' "$output" | grep -qF "$expected_text"; }; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (exit ${status}, launch ${launches} 回, 想定 ${expected_launches} 回)"
    printf '%s\n' "$output"
    fail=$((fail + 1))
  fi
}

assert_wait "最初から速い起動が 2 回続けば 2 回で終わる" "0 0" 2 "アプリの起動にかかった秒数: 0"
assert_wait "遅い起動の後に速い起動が 2 回続いた所で終わる" "7 0 0" 3 "アプリの起動にかかった秒数: 7"
assert_wait "速い起動の間に遅い起動が挟まると数え直す" "0 6 0 0" 4 ""
assert_wait "起動にちょうど 5 秒かかった時は速い側に数える" "5 5" 2 "アプリの起動にかかった秒数: 5"
MAX_SECONDS=10 assert_wait "遅いままなら上限の秒数で warning を出して終わる" "6 6 6 6" 2 "::warning::10 秒待っても"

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

echo "PASS: ${pass} / FAIL: ${fail}"
[ "$fail" -eq 0 ]
