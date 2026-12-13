import XCTest

/// 画面の最初の ScrollView を、`isRefreshed` (更新が終わったかを少し待って返す) が true を返すまで最大 3 回引っ張って更新し、引いた回数を返す。
///
/// swipeDown(velocity: .slow) では CI で引っ張って更新が始まらなかったため、画面の上の 2 割から下の 9 割まで押したまま引き、端で止めてから離す。
/// CI の runner が遅い時に、この操作でも更新が始まらない回があった (head 6b0f5c0 の run 47472447562 で落ち、
/// 同じ head の再実行で通った。操作の合成に 11 秒かかっていた) ため引き直す。引っ張って更新が呼ばれない実装では、何回引いても `isRefreshed` は true にならない
@MainActor
func pullToRefresh(app: XCUIApplication, isRefreshed: () -> Bool) -> Int {
    let scrollView = app.scrollViews.firstMatch
    var pullCount = 0
    repeat {
        pullCount += 1
        scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(
            forDuration: 0.1, thenDragTo: scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)),
            withVelocity: .slow, thenHoldForDuration: 1)
        // 3 回: 遅い runner で 1 回目の操作が更新を始めなかった時のやり直しの上限
    } while !isRefreshed() && pullCount < 3
    return pullCount
}

/// 腸内SNS のタブを開くと、見本の投稿がタイムラインに並ぶことの UI テスト。
final class GutSNSTests: XCTestCase {
    /// 腸内SNS のタブを開き、同梱の見本から調整値の既定の件数 (12 件。Tuning.json の gutPostsPerOpen) の投稿が並ぶことを確かめ、
    /// スクリーンショットをテスト結果に添付する。
    @MainActor
    func testTimelineShowsSamplePosts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        openTab(app: app, title: "腸内SNS")
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        // 見本の投稿は端末の中で作るため、画面が出てから並ぶまでの余裕
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "投稿が並ばない")
        XCTAssertEqual(posts.count, 12)
        XCTAssertFalse(app.descendants(matching: .any)["gut_sns_failed"].exists, "失敗の表示が出ている")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "gut-sns-timeline"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 腸内SNS のタブで下に引っ張ると、投稿を受け取り直して 2 回目以降の投稿に入れ替わることを確かめる。
    /// 見本の投稿は受け取るたびに選び直して入れ替わったかを決まった形で比べられないため、何回目の受け取りかを本文に書く
    /// `GutPostSource` を起動引数 `-uiTestGutPostSource` で使う。
    @MainActor
    func testPullToRefreshReloadsPosts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        openTab(app: app, title: "腸内SNS")
        // 画面を開いた時の受け取りが終わり、投稿が並ぶまでの余裕
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: uiTestWaitTimeout), "画面を開いた時の 1 回目の投稿が並ばない")
        let firstPost = postElement(app: app, text: "受け取り 1 回目")
        // 5 秒: 引っ張っても更新が始まらなかった時に、待ち切らずに次の回で引き直すため、uiTestWaitTimeout より短くする
        // 投稿の一覧の ScrollView には識別子が無いため、テストが選んだ要素の書き方で残す
        recordRepeatedOperation(
            elementName: "腸内SNS の scrollViews.firstMatch (引っ張って更新)",
            operationCount: pullToRefresh(app: app) { firstPost.waitForNonExistence(timeout: 5) })
        XCTAssertFalse(firstPost.exists, "引っ張った後も 1 回目の投稿が残っている")
        // 2 回目以降の受け取りの投稿 (遅い runner で引き直した時は 3 回目・4 回目) に入れ替わっている
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier == %@ AND label MATCHES %@", "gut_post", "(?s).*受け取り [2-4] 回目.*")
            ).firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "引っ張った後に 2 回目以降の投稿に入れ替わらない")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "gut_post").count, 1)
    }

    /// 腸内SNS のタブからほかのタブへ移って戻ると、投稿を受け取り直して 2 回目の投稿に入れ替わることを確かめる。
    /// 標準のタブバーは選んでいないタブの画面を捨てないため、タブを開くたびに受け取り直すことを、何回目の受け取りかを本文に書く
    /// `GutPostSource` (起動引数 `-uiTestGutPostSource`) で確かめる。
    @MainActor
    func testReopeningTabReloadsPosts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        openTab(app: app, title: "腸内SNS")
        // 画面を開いた時の受け取りが終わり、投稿が並ぶまでの余裕
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: uiTestWaitTimeout), "画面を開いた時の 1 回目の投稿が並ばない")
        openTab(app: app, title: "記録")
        openTab(app: app, title: "腸内SNS")
        // タブを開き直した後の受け取り直しが終わり、2 回目の投稿に入れ替わるまでの余裕
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 2 回目").waitForExistence(timeout: uiTestWaitTimeout), "タブを開き直しても 2 回目の投稿に入れ替わらない")
        XCTAssertFalse(postElement(app: app, text: "受け取り 1 回目").exists, "タブを開き直した後も 1 回目の投稿が残っている")
    }

    /// 本文に `text` を含む投稿の行。投稿の行は中の文字を 1 つの要素にまとめて読み上げるため、行の label で探す
    @MainActor
    private func postElement(app: XCUIApplication, text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "gut_post", text))
            .firstMatch
    }

    /// `launchArgument` の `GutPostSource` で腸内SNS のタブを開き、`identifier` の表示が出て、投稿の行が無いことを確かめる。
    /// 段階ごとの表示を取り違えていないことを、ほかの段階の表示が出ていないことでも確かめる
    @MainActor
    private func assertOnlyPhaseShown(launchArguments: [String], identifier: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"] + launchArguments
        app.launch()
        openTab(app: app, title: "腸内SNS")
        // 画面を開いた時の受け取りが終わり、段階の表示が出るまでの余裕
        XCTAssertTrue(
            app.descendants(matching: .any)[identifier].waitForExistence(timeout: uiTestWaitTimeout), "\(identifier) の表示が出ない")
        for otherIdentifier in ["gut_sns_loading", "gut_sns_failed", "gut_sns_empty"] where otherIdentifier != identifier {
            XCTAssertFalse(app.descendants(matching: .any)[otherIdentifier].exists, "\(otherIdentifier) の表示が出ている")
        }
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "gut_post").count, 0)
    }

    /// 投稿を受け取れない時は、失敗の表示 (読み込めなかったことと、引っ張ると読み込み直す案内) が出る。
    @MainActor
    func testFailureShowsFailureMessage() {
        assertOnlyPhaseShown(launchArguments: ["-uiTestGutPostSourceFailing"], identifier: "gut_sns_failed")
    }

    /// 0 件の投稿を受け取った時は、失敗ではなく投稿が無いことの表示が出る。
    @MainActor
    func testEmptyShowsEmptyMessage() {
        assertOnlyPhaseShown(launchArguments: ["-uiTestGutPostSourceEmpty"], identifier: "gut_sns_empty")
    }

    /// 最初の受け取りを待っている間は、読み込み中の表示が出る。
    @MainActor
    func testLoadingShowsProgress() {
        assertOnlyPhaseShown(launchArguments: ["-uiTestGutPostSourceNeverReturning"], identifier: "gut_sns_loading")
    }

    /// 開発者メニューで Private Cloud Compute を選んだ状態では、サーバーの道ではなく端末のモデルの道で投稿を受け取る。
    /// CI (xcode-27 の runner の Simulator) では Private Cloud Compute のモデルから投稿を受け取れず、見本の投稿で埋めずに失敗の表示が出る
    /// (実測: https://github.com/bannzai/kingram/actions/runs/49051797634 でこのテストが通った)。受け取れない理由は確かめていない。
    /// 選んだ状態は UserDefaults の起動引数 (`-<キー> <値>`) で渡す。この渡し方はその起動の間だけ効いて保存されず、
    /// 開発者メニューで選び直すと端末に選択が残ってほかのテストが Private Cloud Compute の道で動くため
    @MainActor
    func testPrivateCloudComputeSelectionUsesLanguageModelPath() {
        assertOnlyPhaseShown(launchArguments: ["-selectedGutPostModel", "privateCloudCompute"], identifier: "gut_sns_failed")
    }
}
