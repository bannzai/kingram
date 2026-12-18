import XCTest

/// App Store に載せるスクリーンショットを撮る UI テスト。CI (`.github/workflows/ci.yml` の「App Store のスクリーンショットを撮る」) が
/// 6.9 インチの iPhone で動かし、添付した画像を `fastlane/screenshots/ja/` に置く (`documents/app-store-submission.md`)。
final class AppStoreScreenshotTests: XCTestCase {
    /// 見本の記録を入れて起動し、5 つのタブを並びの順に開いて、画面の中身が出たのを待ってから画面ごとのスクリーンショットを添付する。
    /// 起動の時点で見本の記録が入り、開発者メニューを開くボタンが無いことも確かめる。添付の名前は fastlane が並べる順と同じ番号で始める
    @MainActor
    func testCaptureAppStoreScreenshots() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-appStoreScreenshot"]
        app.launch()
        XCTAssertTrue(navigationBar(app: app, title: "記録").waitForExistence(timeout: uiTestWaitTimeout), "記録の画面が出ない")
        XCTAssertFalse(app.buttons["developer_menu_open"].exists, "App Store で配るビルドに無い開発者メニューのボタンが写る")

        for (offset, screen) in ([
            ("記録", { $0.navigationBars["記録"] }),
            ("つながり", { $0.descendants(matching: .any)["connection_fiber_card"] }),
            ("菌", { $0.descendants(matching: .any)["bacteria_period"] }),
            ("ふりかえり", { $0.staticTexts["review_fiber_0"] }),
            ("腸内SNS", { $0.descendants(matching: .any)["gut_post"].firstMatch }),
        ] as [(tab: String, shownElement: (XCUIApplication) -> XCUIElement)]).enumerated() {
            openTab(app: app, title: screen.tab)
            XCTAssertTrue(screen.shownElement(app).waitForExistence(timeout: uiTestWaitTimeout), "「\(screen.tab)」の画面の中身が出ない")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "appstore-\(String(format: "%02d", offset + 1))"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        openTab(app: app, title: "ふりかえり")
        // 起動時に見本の記録が入っていれば、ふりかえりの直近の日の食物繊維は 0 でない (見本は直近 7 日の毎日に食べたものを持つ)
        XCTAssertNotEqual(app.staticTexts["review_fiber_6"].label, "0", "起動時に見本の記録が入っていない")
    }
}
