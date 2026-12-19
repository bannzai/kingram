import XCTest

/// ふりかえりの画面の UI テスト。
final class ReviewScreenTests: XCTestCase {
    /// 記録の無い状態でふりかえりのタブを開くと、7 つの日の列が左から順に並び、各列に食物繊維の量・集めた菌・歩いた時間・うんち・実感の行が出て、
    /// うんちのまとめの代わりの説明が出ることを確かめ、画面のスクリーンショットをテスト結果に添付する。
    @MainActor
    func testReviewShowsSevenAlignedDayColumns() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        openTab(app: app, title: "ふりかえり")

        var previousMinX = -CGFloat.infinity
        for index in 0..<7 {
            let fiber = app.staticTexts["review_fiber_\(index)"]
            XCTAssertTrue(fiber.exists, "\(index) 番目の日の食物繊維の量が無い")
            XCTAssertEqual(fiber.label, "0")
            XCTAssertGreaterThan(fiber.frame.minX, previousMinX, "\(index) 番目の日が左から順に並んでいない")
            previousMinX = fiber.frame.minX
            for row in ["bacteria", "walk", "stool", "belly", "skin", "mood"] {
                let cell = app.descendants(matching: .any)["review_\(row)_\(index)"]
                XCTAssertTrue(cell.exists, "\(index) 番目の日の \(row) の行が無い")
                XCTAssertEqual(cell.frame.midX, fiber.frame.midX, accuracy: 1, "\(index) 番目の日の \(row) の行が食物繊維の量と縦にそろっていない")
            }
        }
        XCTAssertFalse(app.staticTexts["review_fiber_7"].exists, "8 日以上並んでいる")
        XCTAssertTrue(app.staticTexts["review_lookback_empty"].exists, "うんちの無い週の説明が無い")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "review-without-records"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 開発者メニューで見本の記録 (直近 7 日分) を入れてからふりかえりのタブを開くと、保存データの記録が列に出て (7 日とも食物繊維が 0 でない)、
    /// うんちのあった日のまとめが出ることを確かめ、アプリの画面のスクリーンショットをテスト結果に添付する。
    @MainActor
    func testReviewShowsSampleRecordsFromDeveloperMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)

        openTab(app: app, title: "ふりかえり")
        for index in 0..<7 {
            let fiber = app.staticTexts["review_fiber_\(index)"]
            XCTAssertTrue(fiber.exists, "\(index) 番目の日の食物繊維の量が無い")
            XCTAssertNotEqual(fiber.label, "0", "\(index) 番目の日に見本の記録の食物繊維が出ていない")
        }
        XCTAssertFalse(app.staticTexts["review_lookback_empty"].exists, "見本の記録にうんちがあるのに、まとめの代わりの説明が出ている")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'review_lookback_fiber_'")).firstMatch.exists, "うんちの日のまとめが無い")
        // 集めた菌の個数は数字で出さない (issue #121)。丸の読み上げにも数字が入らない
        for index in 0..<7 {
            let bacteria = app.descendants(matching: .any)["review_bacteria_\(index)"]
            XCTAssertTrue(bacteria.exists, "\(index) 番目の日の集めた菌の印が無い")
            XCTAssertNil(bacteria.label.firstMatch(of: /[0-9０-９]/), "\(index) 番目の日の集めた菌に数字が出ている: \(bacteria.label)")
        }
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "匹")).firstMatch.exists, "ふりかえりの画面に「匹」が出ている")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "review-with-sample-records"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
