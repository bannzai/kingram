import XCTest

/// 起動すると画面の下に 6 つのタブが並び、各タブでその画面が出ることの UI テスト。
final class LaunchTests: XCTestCase {
    /// タブの文字と、そのタブで出る画面の名前に付けた identifier (`screen_title_<名前>`)。
    private let tabs: [(label: String, identifier: String)] = [
        ("記録", "record"),
        ("つながり", "connection"),
        ("健康への作用", "health_effect"),
        ("菌", "bacteria"),
        ("ふりかえり", "review"),
        ("腸内SNS", "gut_sns"),
    ]

    /// 6 つのタブを順に押し、その画面が出ることを確かめて、画面ごとのスクリーンショットをテスト結果に添付する。
    @MainActor
    func testEachTabShowsItsScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        for (index, tab) in tabs.enumerated() {
            let button = app.tabBars.buttons[tab.label]
            // 5 秒: CI の runner の Simulator でアプリの初回の起動と画面の切り替えが画面に出るまでの余裕
            XCTAssertTrue(button.waitForExistence(timeout: 5), "タブ「\(tab.label)」が画面の下に無い")
            button.tap()
            XCTAssertTrue(app.staticTexts["screen_title_\(tab.identifier)"].waitForExistence(timeout: 5), "タブ「\(tab.label)」の画面が出ない")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "tab-\(index + 1)-\(tab.identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
