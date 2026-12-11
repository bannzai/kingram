#!/usr/bin/env bash
# 配布の workflow (.github/workflows/ios-deploy.yml) が、署名の証明書 (.p12) に入っている名前を run のログで伏せるためのコマンド。
# 個人の開発者アカウントの証明書は名前に氏名を含み、証明書をキーチェーンに取り込む action と xcodebuild がその名前をログに出す。
# public のリポジトリの run のログは誰でも読めるため、取り込む前に GitHub Actions の `::add-mask::` で伏せる。
#
# Usage:
#   P12_PASSWORD=<.p12 のパスワード> bash scripts/mask-signing-identity.sh <.p12 のパス>
#     .p12 の中の鍵と証明書の表示名 (friendlyName)、証明書の commonName と organizationName、
#     commonName から種類とチーム ID を除いた名前 (「Apple Distribution: <名前> (<チーム ID>)」の <名前>) を、
#     1 行に 1 つ `::add-mask::<値>` の形で標準出力に出す。
# exit code: 0 = 1 つ以上出した / 1 = .p12 を読めない・伏せる名前が 1 つも取れない / 2 = 引数の誤り
# 冪等性: 何も書き換えない。同じ .p12 には同じ行を出す。
set -u

if [ "$#" -ne 1 ]; then
  echo "Usage: P12_PASSWORD=<パスワード> bash scripts/mask-signing-identity.sh <.p12 のパス>" >&2
  exit 2
fi
p12_path="$1"

# .p12 の中身を PEM と属性の文で標準出力に出す (追加の引数で鍵・証明書を絞る)。
# -legacy を付けて試し直す理由: macOS のキーチェーンが書き出す .p12 の暗号は、OpenSSL 3 では -legacy を付けないと読めない。
# LibreSSL (macOS の /usr/bin/openssl) は -legacy を知らないため、付けない形を先に試す。
dump_p12() {
  openssl pkcs12 -in "$p12_path" -passin env:P12_PASSWORD "$@" 2>/dev/null \
    || openssl pkcs12 -legacy -in "$p12_path" -passin env:P12_PASSWORD "$@" 2>/dev/null
}

# 伏せる値の候補を 1 行に 1 つ出す。
list_names() {
  # 鍵と証明書の表示名。秘密鍵の PEM はパイプの中だけを通り、sed が表示名の行だけを残す
  dump_p12 -nodes | sed -n 's/^ *friendlyName: *//p'
  # 証明書の commonName と organizationName (OpenSSL と LibreSSL で同じ形になる multiline の表示から取る)
  dump_p12 -nokeys | openssl x509 -noout -subject -nameopt multiline 2>/dev/null \
    | sed -n -e 's/^ *commonName *= *//p' -e 's/^ *organizationName *= *//p'
}

names="$(list_names | sed '/^$/d' | sort -u)"
if [ -z "$names" ]; then
  echo "::error::署名の証明書 (.p12) から、ログで伏せる名前を取れませんでした" >&2
  exit 1
fi

printf '%s\n' "$names" | while IFS= read -r name; do
  echo "::add-mask::$name"
  printf '%s\n' "$name" | sed -n 's/^[^:]*: \(.*\) ([^(]*)$/::add-mask::\1/p'
done
