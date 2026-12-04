import XCTest

/// ふりかえりの画面の UI テスト。
final class ReviewScreenTests: XCTestCase {
    /// 記録の無い状態でふりかえりのタブを開くと、7 つの日の列が左から順に並び、各列に食物繊維の量・集めた菌・歩いた時間・お通じ・実感の行が出て、
    /// お通じのまとめの代わりの説明が出ることを確かめ、画面のスクリーンショットをテスト結果に添付する。
    @MainActor
    func testReviewShowsSevenAlignedDayColumns() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let reviewTab = app.buttons["tab_review"]
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (LaunchTests と同じ)
        XCTAssertTrue(reviewTab.waitForExistence(timeout: 5))
        reviewTab.tap()
        XCTAssertTrue(app.staticTexts["screen_title_review"].waitForExistence(timeout: 5), "ふりかえりの画面が出ない")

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
        XCTAssertTrue(app.staticTexts["review_lookback_empty"].exists, "お通じの無い週の説明が無い")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "review-without-records"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
