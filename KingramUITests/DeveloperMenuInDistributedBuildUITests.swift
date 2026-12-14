import XCTest

/// 配るビルドと同じ構成 (Release) でも、開発者メニューのあるビルド (コンパイル条件 `DEVELOPER_MENU`。TestFlight の内部テスト用のビルド) なら開発者メニューが開けることを確かめる UI テスト。
/// CI は Release の構成に `DEVELOPER_MENU` を足してこのテストだけを流す (.github/workflows/ci.yml)。Release では UI テスト用の起動引数が効かないため、起動引数を渡さない。
final class DeveloperMenuInDistributedBuildUITests: XCTestCase {

    /// 起動引数なしで起動しても記録の画面に開発者メニューを開くボタンがあり、押すと開発者メニュー (見本の記録を入れるボタン) が出ることを確かめ、スクリーンショットを添付する。
    @MainActor
    func testDeveloperMenuOpensWithoutLaunchArguments() {
        let app = XCUIApplication()
        app.launch()
        let openButton = app.buttons["developer_menu_open"]
        XCTAssertTrue(openButton.waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        let recordScreenAttachment = XCTAttachment(screenshot: app.screenshot())
        recordScreenAttachment.name = "distributed-build-record-screen-with-developer-menu-button"
        recordScreenAttachment.lifetime = .keepAlways
        add(recordScreenAttachment)

        openButton.tap()
        XCTAssertTrue(
            app.buttons["developer_menu_insert_sample_records"].waitForExistence(timeout: uiTestWaitTimeout), "開発者メニューを開くボタンを押しても開発者メニューが出ない")
        let developerMenuAttachment = XCTAttachment(screenshot: app.screenshot())
        developerMenuAttachment.name = "distributed-build-developer-menu"
        developerMenuAttachment.lifetime = .keepAlways
        add(developerMenuAttachment)
    }
}
