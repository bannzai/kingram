#!/usr/bin/env bash
# scripts/classify-ui-test-failure.sh が、xcodebuild の出力から runner の側の待ちの切れとテストの側の失敗を見分けることを確かめる。
# 入力の行は https://github.com/bannzai/kingram/actions/runs/50408514175 (1 回目と 2 回目) と、テストの側で落ちた実行の出力から写した。
# Usage: bash scripts/test/test-classify-ui-test-failure.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../classify-ui-test-failure.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

# 出力ファイル (第 2 引数) を分類した結果が、想定 (第 3 引数) と同じことを確かめる。
assert_class() {
  local description="$1" file="$2" expected="$3"
  local actual
  actual=$(bash "$script" "$file" 2>/dev/null)
  if [ "$actual" = "$expected" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (${actual}, 想定 ${expected})"
    fail=$((fail + 1))
  fi
}

# 実行したコマンド (第 3 引数以降) の exit code が、想定した exit code (第 2 引数) と同じことを確かめる。
assert_exit() {
  local description="$1" expected="$2"
  shift 2
  "$@" >/dev/null 2>&1
  local actual=$?
  if [ "$actual" -eq "$expected" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (exit ${actual}, 想定 ${expected})"
    fail=$((fail + 1))
  fi
}

launch_timeout='/Users/runner/work/kingram/kingram/KingramUITests/AppStoreScreenshotTests.swift:21: error: -[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots] : Failed to launch <XCUIApplicationImpl: 0x107a4abc0 app.bannzai.kingram at /Users/runner/Library/Developer/Xcode/DerivedData/Kingram-dbhuknypjohmdkajbfkmgqzptist/Build/Products/Debug-iphonesimulator/Kingram.app> via Xcode: Timed out while launching application via Xcode.'
runner_crash='	KingramUITests-Runner (62360) encountered an error (Early unexpected exit, operation never finished bootstrapping - no restart will be attempted. (Underlying Error: The test runner crashed while preparing to run tests: KingramUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]))'
assertion='/Users/runner/work/kingram/kingram/KingramUITests/AppStoreScreenshotTests.swift:24: error: -[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots] : XCTAssertTrue failed - 「record」の画面の中身が出ない'
unwrap='/Users/runner/work/kingram/kingram/KingramUITests/RecordedPrivateCloudComputePostsScreenshotTests.swift:38: error: -[KingramUITests.RecordedPrivateCloudComputePostsScreenshotTests testCaptureFollowingTimelineWithRecordedPosts] : XCTUnwrap failed: expected non-nil value of type "URL"'

printf '%s\n' "Test Case '-[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots]' started." "    t =     4.31s     Launch app.bannzai.kingram" "$launch_timeout" "** TEST FAILED **" > "$work/launch-timeout.log"
printf '%s\n' "Testing failed:" "" "$runner_crash" "** TEST FAILED **" > "$work/runner-crash.log"
printf '%s\n' "Test Case '-[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots]' started." "$assertion" "** TEST FAILED **" > "$work/assertion.log"
printf '%s\n' "Testing failed:" "	KingramUITests-Runner (62360) encountered an error (The test runner hung at -[XCTWaiter(StallHandling) handleStalledWait:])" "** TEST FAILED **" > "$work/stall-only.log"
printf '%s\n' "$unwrap" "** TEST FAILED **" > "$work/unwrap.log"
printf '%s\n' "$launch_timeout" "$assertion" "** TEST FAILED **" > "$work/both.log"
printf '%s\n' "error: Build input file cannot be found" "** BUILD FAILED **" > "$work/build-failed.log"
printf '%s\n' "/Users/runner/work/kingram/kingram/Kingram/App/KingramApp.swift:12:5: error: cannot find 'foo' in scope" "** TEST BUILD FAILED **" > "$work/compile-error.log"
printf '%s\n' "/Users/runner/work/kingram/kingram/KingramUITests/AppStoreScreenshotTests.swift:21: error: -[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots] : Failed to launch <XCUIApplicationImpl: 0x107a4abc0 app.bannzai.kingram> via Xcode: The application crashed during launch." "** TEST FAILED **" > "$work/launch-crash.log"
printf '%s\n' "xcodebuild: error: Unable to find a device matching the provided destination specifier:" > "$work/destination.log"
printf '%s\n' "Testing failed:" "	KingramUITests-Runner (62360) encountered an error (Early unexpected exit, operation never finished bootstrapping - no restart will be attempted. (Underlying Error: The bundle \"KingramUITests\" couldn't be loaded.))" "** TEST FAILED **" > "$work/bundle-load.log"
printf '%s\n' "Test Case '-[KingramUITests.AppStoreScreenshotTests testCaptureAppStoreScreenshots]' passed (75.288 seconds)." "** TEST SUCCEEDED **" > "$work/succeeded.log"
: > "$work/empty.log"

assert_class "アプリの起動の待ちが切れただけの出力を runner の側とする" "$work/launch-timeout.log" runner
assert_class "テストランナーが準備中に落ちただけの出力を runner の側とする" "$work/runner-crash.log" runner
assert_class "画面の中身を待つ確かめが落ちた出力をテストの側とする" "$work/assertion.log" test
assert_class "XCTUnwrap が落ちた出力をテストの側とする" "$work/unwrap.log" test
assert_class "起動の待ちの切れとテストの失敗が両方ある出力をテストの側とする (runner の側として再実行で流さない)" "$work/both.log" test
assert_class "ビルドの失敗をどちらの印も無いものとする" "$work/build-failed.log" unknown
assert_class "アプリが起動中に落ちた出力を、起動の待ちの切れと似ていてもテストの側とする" "$work/launch-crash.log" test
assert_class "handleStalledWait だけで準備中に落ちたと書いていない出力を runner の側としない" "$work/stall-only.log" unknown
assert_class "コンパイルの失敗をどちらの印も無いものとする" "$work/compile-error.log" unknown
assert_class "xcodebuild の宛先の誤りをどちらの印も無いものとする" "$work/destination.log" unknown
assert_class "テストの bundle が読めずに準備中に落ちた出力を runner の側としない" "$work/bundle-load.log" unknown
assert_class "成功した出力をどちらの印も無いものとする" "$work/succeeded.log" unknown
assert_class "空の出力をどちらの印も無いものとする" "$work/empty.log" unknown
assert_exit "ファイルが無い時を引数の誤りとして止める" 2 bash "$script" "$work/missing.log"
assert_exit "引数の無い呼び出しを引数の誤りとして止める" 2 bash "$script"

echo "PASS: ${pass} / FAIL: ${fail}"
[ "$fail" -eq 0 ]
