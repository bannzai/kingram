import XCTest

/// アプリが起動して最初の画面が出ることの UI テスト。
final class LaunchTests: XCTestCase {
    /// 起動直後の画面にアプリの名前が出る。画面のスクリーンショットをテスト結果に添付する。
    @MainActor
    func testLaunchShowsAppTitle() {
        let app = XCUIApplication()
        app.launch()
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
        XCTAssertTrue(app.staticTexts["app_title"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "launch"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
