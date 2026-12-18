import XCTest

/// App Store に載せるスクリーンショットを撮る UI テスト。CI (`.github/workflows/ci.yml` の「App Store のスクリーンショットを撮る」) が
/// 6.9 インチの iPhone で動かし、添付した画像を `fastlane/screenshots/ja/` に置く (`documents/app-store-submission.md`)。
final class AppStoreScreenshotTests: XCTestCase {
    /// 見本の記録を入れ、5 つのタブを 1 つずつ見出しと端末の枠に入れた画面で起動して、画面の中身が出たのを待ってから画面全体のスクリーンショットを添付する。
    /// 開発者メニューを開くボタンが写らないことと、見本の記録が入っていることも確かめる。添付の名前は fastlane が並べる順と同じ番号で始める
    @MainActor
    func testCaptureAppStoreScreenshots() {
        for (offset, screen)
            in ([
                ("record", { $0.navigationBars["記録"] }),
                ("connection", { $0.staticTexts["connection_selected_food_name"] }),
                ("bacteria", { $0.descendants(matching: .any)["bacteria_period"] }),
                ("review", { $0.staticTexts["review_fiber_0"] }),
                ("gut_sns", { $0.descendants(matching: .any)["gut_post"].firstMatch }),
            ] as [(tab: String, shownElement: (XCUIApplication) -> XCUIElement)]).enumerated()
        {
            let app = XCUIApplication()
            app.launchArguments = ["-inMemoryStore", "-appStoreScreenshot", screen.tab]
            app.launch()
            XCTAssertTrue(screen.shownElement(app).waitForExistence(timeout: uiTestWaitTimeout), "「\(screen.tab)」の画面の中身が出ない")
            XCTAssertFalse(app.buttons["developer_menu_open"].exists, "App Store で配るビルドに無い開発者メニューのボタンが写る")
            if screen.tab == "review" {
                // 起動時に見本の記録が入っていれば、ふりかえりの直近の日の食物繊維は 0 でない (見本は直近 7 日の毎日に食べたものを持つ)
                XCTAssertNotEqual(app.staticTexts["review_fiber_6"].label, "0", "起動時に見本の記録が入っていない")
            }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "appstore-\(String(format: "%02d", offset + 1))"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }
}
