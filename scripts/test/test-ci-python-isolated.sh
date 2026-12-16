#!/usr/bin/env bash
# .github/workflows/ci.yml が python3 を起動する行が、作業ディレクトリに置いた標準ライブラリと同名のモジュールを読まないことを確かめる。
# PR の作業ツリーに json.py や unittest.py を置くと、隔離していない python3 はそれを標準ライブラリより先に読み、CI のテストと判定を差し替えられるため。
# Usage: bash scripts/test/test-ci-python-isolated.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

# 作業ディレクトリに置く、標準ライブラリと同名の偽のモジュール。読まれたら exit 97 で終わる。
for name in json unittest; do
  printf 'raise SystemExit(97)\n' > "$work/$name.py"
done

# 偽のモジュールを置いたディレクトリで、隔離していない python3 が実際に偽のモジュールを読むこと (この検査が差し替えを検出できること) を確かめる。
(cd "$work" && python3 -c 'import json' >/dev/null 2>&1)
if [ $? -eq 97 ]; then
  echo "PASS: 隔離していない python3 は作業ディレクトリの json.py を読む (検査が成り立つ)"
  pass=$((pass + 1))
else
  echo "FAIL: 隔離していない python3 が作業ディレクトリの json.py を読まなかった。この検査では差し替えを検出できない"
  fail=$((fail + 1))
fi

lines=$(grep -E '^[[:space:]]*-?[[:space:]]*run:[[:space:]]*python3([[:space:]]|$)' "$(cd "$(dirname "$0")" && pwd)/../../.github/workflows/ci.yml")
count=$(printf '%s\n' "$lines" | grep -c 'python3' || true)
if [ "$count" -ge 2 ]; then
  echo "PASS: ci.yml から python3 を起動する行を ${count} 行見つけた"
  pass=$((pass + 1))
else
  echo "FAIL: ci.yml から python3 を起動する行を 2 行以上見つけられなかった (${count} 行)"
  fail=$((fail + 1))
fi

# 各行の python3 のオプション (-m かスクリプトの前までの、- で始まる語) を取り出し、同じオプションで偽のモジュールを置いたディレクトリから標準ライブラリを読む。
while IFS= read -r line; do
  [ -n "$line" ] || continue
  command="${line#*run:}"
  read -r -a words <<< "$command"
  options=()
  for word in "${words[@]:1}"; do
    case "$word" in
      -m) break ;;
      -*) options+=("$word") ;;
      *) break ;;
    esac
  done
  (cd "$work" && python3 "${options[@]+"${options[@]}"}" -c 'import json, unittest' >/dev/null 2>&1)
  actual=$?
  if [ "$actual" -eq 0 ]; then
    echo "PASS: 作業ディレクトリの偽のモジュールを読まない:${command}"
    pass=$((pass + 1))
  else
    echo "FAIL: 作業ディレクトリの偽のモジュールを読む (exit ${actual}):${command}"
    fail=$((fail + 1))
  fi
done <<< "$lines"

echo "PASS ${pass} / FAIL ${fail}"
[ "$fail" -eq 0 ]
