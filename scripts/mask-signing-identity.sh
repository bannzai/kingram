#!/usr/bin/env bash
# 配布の workflow (.github/workflows/ios-deploy.yml) が、署名の証明書 (.p12) に入っている名前を run のログで伏せるためのコマンド。
# 個人の開発者アカウントの証明書は名前に氏名を含み、xcodebuild は署名の行 (Signing Identity) にその名前を出す。
# public のリポジトリの run のログは誰でも読めるため、証明書をキーチェーンに取り込む前に GitHub Actions の `::add-mask::` で伏せ、
# 後のどの step の出力でも名前が出ないようにする (macos-26 の runner で、作り物の証明書の名前が伏せられることを実測した:
# https://github.com/bannzai/kingram/actions/runs/48769080845 )。
#
# Usage:
#   P12_PASSWORD=<.p12 のパスワード> bash scripts/mask-signing-identity.sh <.p12 のパス>
#     .p12 の中の鍵と証明書の表示名 (friendlyName)、証明書の commonName と organizationName、
#     commonName から種類とチーム ID を除いた名前 (「Apple Distribution: <名前> (<チーム ID>)」の <名前>) を、
#     1 行に 1 つ `::add-mask::<値>` の形で標準出力に出す。
# exit code: 0 = 1 つ以上出した / 1 = .p12 を読めない・伏せる名前が 1 つも取れない / 2 = 引数の誤り
# 冪等性: 何も書き換えない。同じ .p12 には同じ行を出す。
# pipefail: openssl か文字の加工が途中で失敗した時に、伏せる行を出さないまま成功で終わらせない (伏せずに先へ進むと名前がログに出る)
set -uo pipefail
# 文字の加工をバイト単位にする。macOS の sed は、UTF-8 として読めないバイト (openssl が出す漢字の表示名) があると
# 「illegal byte sequence」で止まる (macos-26 の runner での実測: https://github.com/bannzai/kingram/actions/runs/48768215796 )
export LC_ALL=C

if [ "$#" -ne 1 ]; then
  echo "Usage: P12_PASSWORD=<パスワード> bash scripts/mask-signing-identity.sh <.p12 のパス>" >&2
  exit 2
fi
p12_path="$1"

# .p12 の中身を PEM と属性の文で標準出力に出す (追加の引数で鍵・証明書を絞る)。
# -legacy を付けて試し直す理由: macOS のキーチェーンが書き出す .p12 の暗号は、OpenSSL 3 以降では -legacy を付けないと読めない。
# LibreSSL (macOS の /usr/bin/openssl) は -legacy を知らないため、付けない形を先に試す。
dump_p12() {
  openssl pkcs12 -in "$p12_path" -passin env:P12_PASSWORD "$@" 2>/dev/null \
    || openssl pkcs12 -legacy -in "$p12_path" -passin env:P12_PASSWORD "$@" 2>/dev/null
}

# 証明書の commonName と organizationName を 1 行に 1 つ出す。
# -nameopt に utf8,-esc_msb を足す理由: multiline だけだと ASCII 以外の文字 (漢字の氏名等) が \E5\B1 のような表記になり、
# ログに出る UTF-8 の名前と一致せず伏せられない。-clcerts は、.p12 に中間証明書が入っていても署名の証明書を読むため。
list_subject_names() {
  dump_p12 -nokeys -clcerts | openssl x509 -noout -subject -nameopt multiline,utf8,-esc_msb 2>/dev/null \
    | sed -n -e 's/^ *commonName *= *//p' -e 's/^ *organizationName *= *//p'
}

subject_names="$(list_subject_names)"
if [ -z "$subject_names" ]; then
  echo "::error::署名の証明書 (.p12) から、ログで伏せる名前を取れませんでした" >&2
  exit 1
fi

# 鍵と証明書の表示名 (friendlyName) も伏せる。秘密鍵の PEM はパイプの中だけを通り、sed が表示名の行だけを残す
{
  dump_p12 -nodes | sed -n 's/^ *friendlyName: *//p' &&
  printf '%s\n' "$subject_names"
} | sed '/^$/d' | sort -u | while IFS= read -r name; do
  echo "::add-mask::$name"
  printf '%s\n' "$name" | sed -n 's/^[^:]*: \(.*\) ([^(]*)$/::add-mask::\1/p'
done
