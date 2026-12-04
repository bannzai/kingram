import XCTest

/// 起動すると画面の下に 6 つのタブが並び、各タブでその画面が出ることの UI テスト。
final class LaunchTests: XCTestCase {
    /// 左から順のタブの文字と、タブと画面に付けた identifier の名前 (`tab_<名前>`・`screen_title_<名前>`)。
    private let tabs: [(label: String, identifier: String)] = [
        ("記録", "record"),
        ("つながり", "connection"),
        ("健康への作用", "health_effect"),
        ("菌", "bacteria"),
        ("ふりかえり", "review"),
        ("腸内SNS", "gut_sns"),
    ]

    /// 起動直後に 6 つのタブが画面の下半分に左から順に並んで押せることを確かめ、
    /// 各タブを押してその画面が出ることと、画面ごとのスクリーンショットをテスト結果に添付する。
    @MainActor
    func testEachTabShowsItsScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let screenHeight = app.windows.firstMatch.frame.height
        var previousMinX = -CGFloat.infinity
        for tab in tabs {
            let button = app.buttons["tab_\(tab.identifier)"]
            // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
            XCTAssertTrue(button.waitForExistence(timeout: 5), "タブ「\(tab.label)」が無い")
            XCTAssertTrue(button.isHittable, "タブ「\(tab.label)」が画面に出ていない")
            XCTAssertEqual(button.label, tab.label)
            XCTAssertGreaterThan(button.frame.minY, screenHeight / 2, "タブ「\(tab.label)」が画面の下に無い")
            XCTAssertGreaterThan(button.frame.minX, previousMinX, "タブ「\(tab.label)」が左から順に並んでいない")
            previousMinX = button.frame.minX
        }
        for (index, tab) in tabs.enumerated() {
            app.buttons["tab_\(tab.identifier)"].tap()
            XCTAssertTrue(app.staticTexts["screen_title_\(tab.identifier)"].waitForExistence(timeout: 5), "タブ「\(tab.label)」の画面が出ない")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "tab-\(index + 1)-\(tab.identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
