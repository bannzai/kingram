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

    /// 記録してその日に AI へ送る内容が変わると、腸内SNS のタブを開く前に投稿を受け取っておく (issue #90)。
    /// 何回目の受け取りかを本文に書く `GutPostSource` (起動引数 `-uiTestGutPostSource`) で、記録の後の先読みが 1 回目で、タブを開いた直後に
    /// 読み込みの表示を挟まず、開いた時の受け取り直しが 2 回目になることを確かめる。先読みが呼ばれない実装では、開いた時の受け取りが 1 回目になり、
    /// 「受け取り 2 回目」が出ずに落ちる (この source はすぐ返るため、読み込みの表示の有無だけでは先読みの有無を見分けられない)
    @MainActor
    func testRecordingPrefetchesPostsBeforeOpeningTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        // 4 秒: 先読みの待ち (2 秒) の後に、先読みの受け取りが終わるまでの余裕
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        // 画面が出るのを待ってから (投稿は待たずに) 読み込みの表示が無いことを見る。画面が出る前に見ると、先読みが無くても通るため
        XCTAssertTrue(navigationBar(app: app, title: "腸内SNS").waitForExistence(timeout: uiTestWaitTimeout), "腸内SNS の画面が出ない")
        XCTAssertFalse(app.descendants(matching: .any)["gut_sns_loading"].exists, "記録の後に開いたのに読み込みの表示が出ている")
        // 開いた時の受け取り直しが 2 回目になる (1 回目は記録の後の先読み。開いた時の受け取り直しはすぐ返るため、1 回目の投稿は確かめる前に入れ替わっていることがある)
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 2 回目").waitForExistence(timeout: uiTestWaitTimeout), "開いた時の受け取り直しの投稿に入れ替わらない")
    }

    /// 1 週間前の日を今日として開いたままの先読み (開いたまま日をまたいだ状態) は、日付が変わった通知が届くと先読みの日を今日に求め直し、
    /// その後の記録で先読みする (issue #90)。見本の記録 (今日から 6 日前まで) は 1 週間前の日の依頼を変えないため、求め直さない実装では先読みせず、
    /// 開き直した時の受け取りが 2 回目になって「受け取り 3 回目」が出ずに落ちる
    @MainActor
    func testPrefetchFollowsDateChangeNotification() {
        let app = launchAppWithCountingGutPostSource()
        keepPrefetcherOnPreviousWeekAndAssertNotPrefetched(app: app)
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        // 2 回押す: CI の runner ではタップが効かないことがあり (issue #63)、この通知は 2 回目に何も変えないため
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_post_significant_time_change")
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_post_significant_time_change")
        // 見本の記録を入れるボタンは開発者メニューの上の方にあるため、開き直して先頭から押す
        closeDeveloperMenu(app: app)
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        assertPrefetchedBeforeReopeningTab(app: app, failureMessage: "日付が変わった通知の後の記録で先読みしない")
    }

    /// 1 週間前の日を今日として開いたままの先読みは、アプリが前に戻ると先読みの日を今日に求め直し、その後の記録で先読みする (issue #90)。
    /// 落ちる理由は `testPrefetchFollowsDateChangeNotification` と同じ
    @MainActor
    func testPrefetchFollowsReturningToForeground() {
        let app = launchAppWithCountingGutPostSource()
        keepPrefetcherOnPreviousWeekAndAssertNotPrefetched(app: app)
        XCUIDevice.shared.press(.home)
        app.activate()
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        assertPrefetchedBeforeReopeningTab(app: app, failureMessage: "前に戻った後の記録で先読みしない")
    }

    /// 今日の記録がある状態で先読みの日を今日に求め直しても、求め直しだけでは先読みしない (issue #132)。
    /// 先読みはその日の記録だけを読むため、日を求め直すと読む記録が 1 週間前の日 (記録なし) から今日の記録に変わる。
    /// これを記録を足したと取り違える実装では、腸内SNS を開く前に先読みして、開いた時の受け取りが 2 回目になり「受け取り 1 回目」が出ずに落ちる
    @MainActor
    func testRecomputingPrefetchDayWithTodaysRecordsDoesNotPrefetch() {
        let app = launchAppWithCountingGutPostSource()
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        // 2 回押す: keepPrefetcherOnPreviousWeekAndAssertNotPrefetched と同じ理由
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_keep_gut_post_prefetcher_on_previous_week")
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_keep_gut_post_prefetcher_on_previous_week")
        // 見本の記録を入れるボタンは開発者メニューの上の方にあるため、開き直して先頭から押す
        closeDeveloperMenu(app: app)
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        // 2 回押す: testPrefetchFollowsDateChangeNotification と同じ理由
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_post_significant_time_change")
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_post_significant_time_change")
        closeDeveloperMenu(app: app)
        // 4 秒: testRecordingPrefetchesPostsBeforeOpeningTab と同じ。先読みがあれば受け取りが終わっている長さ
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: uiTestWaitTimeout),
            "開いた時の受け取りが 1 回目でない (先読みの日を求め直しただけで先読みした)")
    }

    /// 何回目の受け取りかを本文に書く `GutPostSource` (起動引数 `-uiTestGutPostSource`) と、保存しない記録でアプリを開き、記録の画面が出るまで待つ
    @MainActor
    private func launchAppWithCountingGutPostSource() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        return app
    }

    /// 開発者メニューで先読みの日を 1 週間前のままにし、見本の記録を入れても先読みしない (腸内SNS を開いた時の受け取りが 1 回目になる) ことを確かめてから、
    /// 記録を全部消して記録の画面に戻る。1 週間前のままにする操作が効かなかった時に、後の確かめが今日のままの先読みで通ってしまわないため。
    /// 記録を消すのは、日を求め直した後に見本の記録を入れて、今日の依頼を変えるため (見本の記録は何回入れても 1 組で、入れたままだと依頼が変わらない)
    @MainActor
    private func keepPrefetcherOnPreviousWeekAndAssertNotPrefetched(app: XCUIApplication) {
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        // 2 回押す: CI の runner ではタップが効かないことがあり (issue #63)、この操作は今の時刻から 1 週間前を求めるため 2 回目に何も変えない
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_keep_gut_post_prefetcher_on_previous_week")
        tapDeveloperMenuOperation(app: app, identifier: "developer_menu_keep_gut_post_prefetcher_on_previous_week")
        // 見本の記録を入れるボタンは開発者メニューの上の方にあるため、開き直して先頭から押す
        closeDeveloperMenu(app: app)
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        // 4 秒: testRecordingPrefetchesPostsBeforeOpeningTab と同じ。先読みがあれば受け取りが終わっている長さ
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: uiTestWaitTimeout),
            "先読みの日を 1 週間前のままにしたのに、見本の記録で先読みした (1 週間前のままにする操作が効いていない)")
        openTab(app: app, title: "記録")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        tapUntilMatches(
            button: app.buttons["developer_menu_delete_all_records"],
            observed: app.staticTexts["developer_menu_count_meals"],
            condition: NSPredicate(format: "label == %@", "0 件"),
            failureMessage: "記録を全部消すボタンを 3 回押しても食べたものが 0 件にならない"
        )
        closeDeveloperMenu(app: app)
    }

    /// 開いている開発者メニューで、押しても見た目の変わらない操作 `identifier` を、押せる所までなぞって押す
    @MainActor
    private func tapDeveloperMenuOperation(app: XCUIApplication, identifier: String) {
        let button = app.buttons[identifier]
        // 6 回: tapDeveloperMenuButton と同じ。調整値の全ての行の下にある操作まで、画面 2 枚分あまりをなぞる上限
        for _ in 0..<6 where !(button.exists && button.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(button.exists && button.isHittable, "開発者メニューに \(identifier) が無い")
        button.tap()
    }

    /// `keepPrefetcherOnPreviousWeekAndAssertNotPrefetched` の後の記録から先読みの待ちを過ぎて腸内SNS を開き直し、受け取りが 3 回目
    /// (1 回目は先読みしないことを確かめた時に開いた分、2 回目は先読み) になることを確かめる
    @MainActor
    private func assertPrefetchedBeforeReopeningTab(app: XCUIApplication, failureMessage: String) {
        // 4 秒: testRecordingPrefetchesPostsBeforeOpeningTab と同じ。先読みがあれば受け取りが終わっている長さ
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(postElement(app: app, text: "受け取り 3 回目").waitForExistence(timeout: uiTestWaitTimeout), failureMessage)
    }

    /// アプリを開いただけで何も記録しなければ、腸内SNS のタブを開く前に投稿を受け取らない (issue #90)。
    /// 何回目の受け取りかを本文に書く `GutPostSource` で、先読みの待ち (2 秒) を過ぎてから開いた時の受け取りが 1 回目になることを確かめる。
    /// アプリを開いた時の依頼でも先読みする実装では、開いた時の受け取りが 2 回目になって落ちる
    @MainActor
    func testOpeningAppWithoutRecordingDoesNotPrefetch() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        XCTAssertTrue(navigationBar(app: app, title: "記録").waitForExistence(timeout: uiTestWaitTimeout), "記録の画面が出ない")
        // 4 秒: testRecordingPrefetchesPostsBeforeOpeningTab と同じ。先読みがあれば受け取りが終わっている長さ
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(
            postElement(app: app, text: "受け取り 1 回目").waitForExistence(timeout: uiTestWaitTimeout), "開いた時の受け取りが 1 回目でない (アプリを開いただけで先読みした)")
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

    /// 開発者メニューで Claude の道 (`server`) を選んだ状態では、Private Cloud Compute ではなくサーバーの `generateGutPosts` で投稿を受け取る
    /// (開発者メニューのあるビルドで 2 つの道を読み比べられることを確かめる。issue #98・#147)。端末のモデルは `-uiTestGutPostWriter` で決まった投稿を書くものに差し替え、
    /// その本文が並ばず、差し替えのサーバー (`-uiTestServer`) の投稿だけが並ぶことを確かめる。
    /// 選んだ状態は UserDefaults の起動引数 (`-<キー> <値>`) で渡す。この渡し方はその起動の間だけ効いて保存されず、
    /// 開発者メニューで選び直すと端末に選択が残ってほかのテストが Claude の道で動くため
    @MainActor
    func testServerSelectionUsesClaudePathInDeveloperMenuBuild() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestAIConsentAllowed", "-uiTestServer", "-uiTestGutPostWriter", "-selectedGutPostModel", "server"]
        app.launch()
        openTab(app: app, title: "腸内SNS")
        // UITestKingramServer.generatedPostText。UI テストのターゲットからアプリの定義を読めないため書き写す
        XCTAssertTrue(postElement(app: app, text: "AI が作った 今日の投稿").waitForExistence(timeout: uiTestWaitTimeout), "Claude の道の投稿が並ばない")
        // KingramApp の UITestGutPostWriter が書く本文 (uiTestGutPostWriterText)
        XCTAssertFalse(postElement(app: app, text: "端末のモデルの道で書いた UI テストの投稿").exists, "Private Cloud Compute の道を通った")
        XCTAssertFalse(app.descendants(matching: .any)["gut_sns_failed"].exists, "失敗の表示が出ている")
    }
}
