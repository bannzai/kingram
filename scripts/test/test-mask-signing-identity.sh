#!/usr/bin/env bash
# scripts/mask-signing-identity.sh が、.p12 の証明書の名前を伏せる行を出し、読めない .p12 では止まることを確かめる。
# Usage: bash scripts/test/test-mask-signing-identity.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../mask-signing-identity.sh"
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

# 第 1 引数の exit code が第 2 引数と等しい。
exit_code_is() {
  [ "$1" -eq "$2" ]
}

# ファイル (第 1 引数) に、行の全体が第 2 引数と同じ行がある。
has_line() {
  grep -qxF -- "$2" "$1"
}

# 配布証明書と同じ形の名前 (種類: 名前 (チーム ID)) の、自己署名の証明書を入れた .p12 を作る
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -keyout "$work/key.pem" -out "$work/cert.pem" \
  -subj "/CN=Apple Distribution: Hanako Example (ABCDE12345)/O=Example Organization/C=JP" 2>/dev/null
openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
  -name "Example Key Label" -passout pass:test-password -out "$work/identity.p12" 2>/dev/null

P12_PASSWORD=test-password bash "$script" "$work/identity.p12" > "$work/masks.txt" 2>/dev/null
assert "読める .p12 は exit 0" exit_code_is "$?" 0
assert "証明書の commonName の全体を伏せる" has_line "$work/masks.txt" "::add-mask::Apple Distribution: Hanako Example (ABCDE12345)"
assert "commonName から種類とチーム ID を除いた名前を伏せる" has_line "$work/masks.txt" "::add-mask::Hanako Example"
assert "証明書の organizationName を伏せる" has_line "$work/masks.txt" "::add-mask::Example Organization"
assert "鍵と証明書の表示名を伏せる" has_line "$work/masks.txt" "::add-mask::Example Key Label"
assert "伏せる行のほかは出さない" test "$(grep -cv '^::add-mask::' "$work/masks.txt")" -eq 0

# 名前に ASCII 以外の文字がある証明書 (漢字の氏名)
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -utf8 \
  -keyout "$work/key-ja.pem" -out "$work/cert-ja.pem" \
  -subj "/CN=Apple Distribution: 山田 花子 (ABCDE12345)/O=山田 花子/C=JP" 2>/dev/null
openssl pkcs12 -export -inkey "$work/key-ja.pem" -in "$work/cert-ja.pem" \
  -passout pass:test-password -out "$work/identity-ja.p12" 2>/dev/null
P12_PASSWORD=test-password bash "$script" "$work/identity-ja.p12" > "$work/masks-ja.txt" 2>/dev/null
assert "漢字の名前の commonName の全体を、UTF-8 のまま伏せる" has_line "$work/masks-ja.txt" "::add-mask::Apple Distribution: 山田 花子 (ABCDE12345)"
assert "漢字の名前を、UTF-8 のまま伏せる" has_line "$work/masks-ja.txt" "::add-mask::山田 花子"

# 漢字の表示名を付けた .p12 (キーチェーンの書き出しと同じ古い暗号。古い暗号で作れない openssl では今の暗号で作る)
openssl pkcs12 -export -legacy -inkey "$work/key-ja.pem" -in "$work/cert-ja.pem" \
  -name "山田 花子" -passout pass:test-password -out "$work/identity-ja-label.p12" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$work/key-ja.pem" -in "$work/cert-ja.pem" \
    -name "山田 花子" -passout pass:test-password -out "$work/identity-ja-label.p12" 2>/dev/null
P12_PASSWORD=test-password bash "$script" "$work/identity-ja-label.p12" > "$work/masks-ja-label.txt" 2>/dev/null
assert "漢字の表示名がある .p12 は exit 0" exit_code_is "$?" 0
assert "漢字の表示名がある .p12 でも、commonName の全体を伏せる" has_line "$work/masks-ja-label.txt" "::add-mask::Apple Distribution: 山田 花子 (ABCDE12345)"
assert "漢字の表示名がある .p12 でも、名前を伏せる" has_line "$work/masks-ja-label.txt" "::add-mask::山田 花子"

# パスワードが違う (中身を読めない)
P12_PASSWORD=wrong-password bash "$script" "$work/identity.p12" > "$work/wrong.txt" 2>/dev/null
assert "パスワードが違う時は exit 1" exit_code_is "$?" 1
assert "パスワードが違う時は伏せる行を出さない" test ! -s "$work/wrong.txt"

# .p12 でないファイル
printf 'p12 ではない' > "$work/not-p12.p12"
P12_PASSWORD=test-password bash "$script" "$work/not-p12.p12" > /dev/null 2>&1
assert ".p12 でないファイルは exit 1" exit_code_is "$?" 1

# 引数の誤り
P12_PASSWORD=test-password bash "$script" > /dev/null 2>&1
assert "引数が無い時は exit 2" exit_code_is "$?" 2

echo "PASS=$pass FAIL=$fail"
[ "$fail" -eq 0 ]
