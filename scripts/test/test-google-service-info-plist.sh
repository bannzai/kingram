#!/usr/bin/env bash
# scripts/google-service-info-plist.sh が、Firebase の設定ファイルを正しい時だけ戻し、アプリに入っていない時に止めることを確かめる。
# Usage: bash scripts/test/test-google-service-info-plist.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../google-service-info-plist.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

# 条件 (第 2 引数以降のコマンド) が成り立つことを確かめる。
assert() {
  local description="$1"
  shift
  if "$@"; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description"
    fail=$((fail + 1))
  fi
}

# restore を base64 の値 (第 1 引数) と出力先 (第 2 引数) で実行し、exit code を返す。
run_restore() {
  GOOGLE_SERVICE_INFO_PLIST_BASE64="$1" bash "$script" restore "$2" 2>/dev/null
}

# 第 1 引数の exit code が第 2 引数と等しい。
exit_code_is() {
  [ "$1" -eq "$2" ]
}

plist='<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>PROJECT_ID</key><string>example</string></dict></plist>'

# 正しい値: 戻した内容が元の plist と一致する
run_restore "$(printf '%s' "$plist" | base64 | tr -d '\n')" "$work/ok.plist"
assert "正しい値は exit 0 で戻す" exit_code_is "$?" 0
assert "戻した内容が元の plist と同じ" test "$(cat "$work/ok.plist" 2>/dev/null)" = "$plist"

# 空の値
run_restore "" "$work/empty.plist"
assert "空の値は exit 1" exit_code_is "$?" 1
assert "空の値では出力先を作らない" test ! -e "$work/empty.plist"

# 空の値で、出力先に前の実行のファイルが残っている
printf '%s' "$plist" > "$work/stale.plist"
run_restore "" "$work/stale.plist"
assert "空の値では前からあった出力先も消す" test ! -e "$work/stale.plist"

# base64 として戻せない値
run_restore "これは base64 ではない!" "$work/not-base64.plist"
assert "base64 でない値は exit 1" exit_code_is "$?" 1
assert "base64 でない値では出力先を残さない" test ! -e "$work/not-base64.plist"

# base64 としては戻せるが plist ではない値
run_restore "$(printf 'plist ではない文' | base64 | tr -d '\n')" "$work/not-plist.plist"
assert "plist でない内容は exit 1" exit_code_is "$?" 1
assert "plist でない内容では出力先を残さない" test ! -e "$work/not-plist.plist"

# 作業ディレクトリに標準ライブラリと同じ名前のファイル (何でも plist として通す plistlib.py) があっても、それを読まない
mkdir -p "$work/planted"
printf 'def load(file):\n    return {}\n' > "$work/planted/plistlib.py"
(cd "$work/planted" && run_restore "$(printf 'plist ではない文' | base64 | tr -d '\n')" "$work/planted-output.plist")
assert "作業ディレクトリの plistlib.py があっても plist でない内容は exit 1" exit_code_is "$?" 1

# アプリに設定ファイルが入っている・入っていない
mkdir -p "$work/With.app" "$work/Without.app"
printf '%s' "$plist" > "$work/With.app/GoogleService-Info.plist"
bash "$script" verify-bundled "$work/With.app" 2>/dev/null
assert "設定ファイルが入ったアプリは exit 0" exit_code_is "$?" 0
bash "$script" verify-bundled "$work/Without.app" 2>/dev/null
assert "設定ファイルが入っていないアプリは exit 1" exit_code_is "$?" 1

# 引数の誤り
bash "$script" restore 2>/dev/null
assert "引数が足りない時は exit 2" exit_code_is "$?" 2
bash "$script" unknown "$work/x" 2>/dev/null
assert "知らないコマンドは exit 2" exit_code_is "$?" 2

echo "PASS=$pass FAIL=$fail"
[ "$fail" -eq 0 ]
