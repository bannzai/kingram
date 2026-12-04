import XCTest

/// 腸内SNS のタブを開くと、見本の投稿がタイムラインに並ぶことの UI テスト。
final class GutSNSTests: XCTestCase {
    /// 腸内SNS のタブを開き、同梱の見本から調整値の既定の件数 (12 件。Tuning.json の gutPostsPerOpen) の投稿が並ぶことを確かめ、
    /// スクリーンショットをテスト結果に添付する。
    @MainActor
    func testTimelineShowsSamplePosts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let tab = app.buttons["tab_gut_sns"]
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (LaunchTests と同じ)
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "腸内SNS のタブが無い")
        tab.tap()
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        // 5 秒: 見本の投稿は端末の中で作るため、画面が出てから並ぶまでの余裕
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: 5), "投稿が並ばない")
        XCTAssertEqual(posts.count, 12)
        XCTAssertFalse(app.descendants(matching: .any)["gut_sns_failed"].exists, "失敗の表示が出ている")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "gut-sns-timeline"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 腸内SNS のタブで下に引っ張って更新した後も、失敗の表示にならず、同じ件数の投稿が並ぶことを確かめる。
    /// 見本の投稿は受け取るたびに選び直すため、中身が入れ替わったかは比べない (同じ組を引くことがあり、結果が実行ごとに変わる)。
    @MainActor
    func testPullToRefreshKeepsTimeline() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let tab = app.buttons["tab_gut_sns"]
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (LaunchTests と同じ)
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "腸内SNS のタブが無い")
        tab.tap()
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        // 5 秒: 見本の投稿は端末の中で作るため、画面が出てから並ぶまでの余裕
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: 5), "投稿が並ばない")
        app.scrollViews.firstMatch.swipeDown(velocity: .slow)
        // 5 秒: 引っ張った後の受け取り直しが終わり、投稿が並び直すまでの余裕
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: 5), "引っ張った後に投稿が並ばない")
        XCTAssertEqual(posts.count, 12)
        XCTAssertFalse(app.descendants(matching: .any)["gut_sns_failed"].exists, "引っ張った後に失敗の表示が出ている")
    }
}
