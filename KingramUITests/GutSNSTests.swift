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

    /// 腸内SNS のタブで下に引っ張ると、投稿を受け取り直して 2 回目の投稿に入れ替わることを確かめる。
    /// 見本の投稿は受け取るたびに選び直して入れ替わったかを決まった形で比べられないため、何回目の受け取りかを本文に書く
    /// `GutPostSource` を起動引数 `-uiTestGutPostSource` で使う。
    @MainActor
    func testPullToRefreshReloadsPosts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        let tab = app.buttons["tab_gut_sns"]
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (LaunchTests と同じ)
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "腸内SNS のタブが無い")
        tab.tap()
        // 5 秒: 画面を開いた時の受け取りが終わり、投稿が並ぶまでの余裕
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: 5), "画面を開いた時の 1 回目の投稿が並ばない")
        // swipeDown(velocity: .slow) では CI で引っ張って更新が始まらなかった (2 回目に入れ替わらなかった) ため、
        // 画面の上の 2 割から下の 9 割まで押したまま引き、端で止めてから離す
        let scrollView = app.scrollViews.firstMatch
        scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(
            forDuration: 0.1, thenDragTo: scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)),
            withVelocity: .slow, thenHoldForDuration: 1)
        // 5 秒: 引っ張った後の受け取り直しが終わり、投稿が入れ替わるまでの余裕
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 2 回目").waitForExistence(timeout: 5), "引っ張った後に 2 回目の投稿に入れ替わらない")
        XCTAssertFalse(postElement(app: app, text: "受け取り 1 回目").exists, "引っ張った後も 1 回目の投稿が残っている")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "gut_post").count, 1)
    }

    /// 本文に `text` を含む投稿の行。投稿の行は中の文字を 1 つの要素にまとめて読み上げるため、行の label で探す
    @MainActor
    private func postElement(app: XCUIApplication, text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "gut_post", text))
            .firstMatch
    }
}
