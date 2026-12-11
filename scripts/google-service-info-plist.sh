#!/usr/bin/env bash
# 配布の workflow (.github/workflows/ios-deploy.yml) が、Firebase の設定ファイル GoogleService-Info.plist を扱うためのコマンド。
# 設定ファイルはリポジトリに入れていない (documents/adr/0003-firebase-server-for-ai.md)。設定ファイルが無いビルドは
# Firebase を使わずに動き (Kingram/Server/FirebaseSetup.swift)、サーバーの機能が出ない版が配られるため、戻す時と配る前に検査する。
#
# Usage:
#   bash scripts/google-service-info-plist.sh restore <出力先のパス>
#     環境変数 GOOGLE_SERVICE_INFO_PLIST_BASE64 (設定ファイルを base64 にした値) を戻して、出力先に書く。
#   bash scripts/google-service-info-plist.sh verify-bundled <.app のパス>
#     ビルドしたアプリの直下に設定ファイルが入っていることを確かめる。
# exit code: 0 = 成功 / 1 = 値が空・base64 として戻せない・plist として読めない・アプリに入っていない / 2 = 引数の誤り
# 冪等性: restore は同じ値なら同じ内容で出力先を上書きする。失敗した時は出力先を残さない (前からあったファイルも消す)。verify-bundled は何も書かない。
set -u

# plist として読めるファイルかを確かめる。workflow (macOS) とテスト (Linux の CI) の両方で動くよう、plutil ではなく python3 の標準ライブラリで読む。
# -I を付ける理由: python3 -c は付けないと作業ディレクトリを import の読み込み先の先頭に入れるため、
# リポジトリの直下に置かれた plistlib.py が、secret を環境変数に持つこのプロセスで標準ライブラリより先に実行される。
is_plist() {
  python3 -I -c 'import plistlib, sys; plistlib.load(open(sys.argv[1], "rb"))' "$1" 2>/dev/null
}

# 環境変数の base64 の値を設定ファイルに戻して output_path に書く。
restore() {
  local output_path="$1"
  if [ -z "${GOOGLE_SERVICE_INFO_PLIST_BASE64:-}" ]; then
    rm -f "$output_path"
    echo "::error::Secret GOOGLE_SERVICE_INFO_PLIST_BASE64 が空です" >&2
    return 1
  fi
  if ! printf '%s' "$GOOGLE_SERVICE_INFO_PLIST_BASE64" | base64 --decode > "$output_path" 2>/dev/null; then
    rm -f "$output_path"
    echo "::error::GOOGLE_SERVICE_INFO_PLIST_BASE64 を base64 として戻せません" >&2
    return 1
  fi
  if ! is_plist "$output_path"; then
    rm -f "$output_path"
    echo "::error::GOOGLE_SERVICE_INFO_PLIST_BASE64 を戻した内容が plist として読めません" >&2
    return 1
  fi
}

# ビルドしたアプリ (app_path) の直下に設定ファイルがあることを確かめる。
verify_bundled() {
  local app_path="$1"
  if [ ! -f "$app_path/GoogleService-Info.plist" ]; then
    echo "::error::GoogleService-Info.plist がアプリに入っていません: $app_path" >&2
    return 1
  fi
}

if [ "$#" -ne 2 ]; then
  echo "Usage: bash scripts/google-service-info-plist.sh (restore <出力先のパス> | verify-bundled <.app のパス>)" >&2
  exit 2
fi

case "$1" in
  restore) restore "$2" ;;
  verify-bundled) verify_bundled "$2" ;;
  *)
    echo "知らないコマンド: $1" >&2
    exit 2
    ;;
esac
