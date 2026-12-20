import XCTest

/// 菌の画面の UI テスト。記録が無い状態と、見本の記録がある状態 (今日・1 週間) で画面を開き、スクリーンショットを添付する。
final class BacteriaScreenTests: XCTestCase {
    /// 菌のタブを押して菌の画面を出す。
    @MainActor
    private func openBacteriaScreen(app: XCUIApplication) {
        openTab(app: app, title: "菌")
    }

    /// 記録の画面のナビゲーションバーから開発者メニューを開いて見本の記録を入れ、閉じて記録の画面に戻る。
    @MainActor
    private func insertSampleRecordsFromDeveloperMenu(app: XCUIApplication) {
        let openButton = app.buttons["developer_menu_open"]
        XCTAssertTrue(openButton.waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openButton.tap()
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
    }

    /// 菌ごとの多さの行 (識別子が `bacteria_count_` で始まる要素)。
    @MainActor
    private func bacteriumCountRows(app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "bacteria_count_"))
    }

    /// 菌の画面の一覧と旅立った行に、菌の個数 (数字と「匹」) が出ていないことを確かめる (issue #121)。
    @MainActor
    private func assertNoBacteriaCountShown(app: XCUIApplication) {
        // 旅立った行の「この 1 週間」の 1 は期間の名前で、菌の個数ではないため除いて見る
        for label in bacteriumCountRows(app: app).allElementsBoundByIndex.map(\.label) + [app.staticTexts["bacteria_departed"].label.replacingOccurrences(of: "1 週間", with: "")] {
            XCTAssertNil(label.firstMatch(of: /[0-9０-９]/), "菌の画面に数字が出ている: \(label)")
        }
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "匹")).firstMatch.exists, "菌の画面に「匹」が出ている")
    }

    /// 画面のスクリーンショットを `name` でテスト結果に添付する。
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 記録の画面で食材を名前で絞り込んで印を付け、「完了」で閉じて量を入れずに記録する。
    @MainActor
    private func recordFoodWithoutGrams(app: XCUIApplication, query: String, foodID: String) {
        app.descendants(matching: .any).matching(identifier: "record_add_meal").firstMatch.tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: uiTestWaitTimeout), "食材を選ぶ画面が出ない")
        searchField.tap()
        searchField.typeText(query)
        let food = app.descendants(matching: .any).matching(identifier: "record_food_\(foodID)").firstMatch
        XCTAssertTrue(food.waitForExistence(timeout: uiTestWaitTimeout), "絞り込んだ一覧に \(foodID) が無い")
        food.tap()
        app.buttons.matching(identifier: "record_food_picker_done").firstMatch.tap()
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: searchField)], timeout: uiTestWaitTimeout) == .completed,
            "「完了」を押しても食材を選ぶ画面が閉じない")
    }

    /// issue #171 で足した菌が菌の画面に出る。納豆を記録するとエクオールをつくる菌、さばを記録するとロゼブリアの行が出る。
    @MainActor
    func testBacteriaAddedInIssue171AppearAfterRecordingNattoAndMackerel() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "record_add_meal").firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "記録の画面が出ない")
        recordFoodWithoutGrams(app: app, query: "納豆", foodID: "food:mext-8-2023:04046")
        recordFoodWithoutGrams(app: app, query: "さば", foodID: "food:mext-8-2023:10154")
        openBacteriaScreen(app: app)
        for bacteriumID in ["bacterium:species:slackia-isoflavoniconvertens", "bacterium:genus:roseburia"] {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(identifier: "bacteria_count_\(bacteriumID)").firstMatch.waitForExistence(timeout: uiTestWaitTimeout),
                "菌の画面に \(bacteriumID) の行が出ない")
        }
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "bacteria_count_bacterium:genus:gordonibacter").firstMatch.exists, "くるみを記録していないのにゴルドニバクターの行が出た")
        attachScreenshot(app: app, name: "bacteria-issue171-natto-mackerel")
    }

    /// 記録が無い時は、菌ごとの多さの一覧と旅立った行の代わりに記録を促す 1 行が出る。
    @MainActor
    func testEmptyStateShowsPromptLine() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        openBacteriaScreen(app: app)
        XCTAssertTrue(app.staticTexts["bacteria_empty_message"].waitForExistence(timeout: uiTestWaitTimeout), "記録を促す 1 行が出ない")
        XCTAssertEqual(bacteriumCountRows(app: app).count, 0, "記録が無いのに菌の数の行が出た")
        XCTAssertFalse(app.staticTexts["bacteria_departed"].exists, "うんちが無いのに旅立った行が出た")
        attachScreenshot(app: app, name: "bacteria-1-empty")
    }

    /// 見本の記録がある時は、今日の菌ごとの多さの一覧とうんちで旅立った行が出る。1 週間に切り替えると旅立った行が 1 週間の文になる。
    /// どちらの期間も、菌の個数 (数字と「匹」) は画面のどこにも出ない (issue #121)。
    @MainActor
    func testRecordsShowCountsAndDepartureForTodayAndWeek() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        insertSampleRecordsFromDeveloperMenu(app: app)
        openBacteriaScreen(app: app)
        XCTAssertTrue(bacteriumCountRows(app: app).firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "今日の菌の数の行が出ない")
        XCTAssertTrue(app.staticTexts["bacteria_departed"].exists, "今日のうんちで旅立った行が出ない")
        XCTAssertFalse(app.staticTexts["bacteria_empty_message"].exists, "記録があるのに記録を促す 1 行が出た")
        assertNoBacteriaCountShown(app: app)
        attachScreenshot(app: app, name: "bacteria-2-today")

        tapUntilMatches(
            button: app.buttons["1 週間"],
            observed: app.staticTexts["bacteria_departed"],
            condition: NSPredicate(format: "label BEGINSWITH %@", "この 1 週間"),
            failureMessage: "1 週間を 3 回押しても 1 週間の旅立った行が出ない"
        )
        assertNoBacteriaCountShown(app: app)
        attachScreenshot(app: app, name: "bacteria-3-week")
    }

    /// アプリを後ろに回して前に戻した時 (期間を読み直す時) も、今日の一覧と旅立った行が出たまま、一覧の菌が変わらない。
    @MainActor
    func testReturningToForegroundKeepsTodayCounts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        insertSampleRecordsFromDeveloperMenu(app: app)
        openBacteriaScreen(app: app)
        XCTAssertTrue(bacteriumCountRows(app: app).firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "今日の菌の数の行が出ない")
        let rowIdentifiersBefore = bacteriumCountRows(app: app).allElementsBoundByIndex.map(\.identifier)
        XCUIDevice.shared.press(.home)
        // 後ろに回ったアプリは、すぐに止められて runningBackgroundSuspended になることがあるため、前に出ていないことを待つ
        // 通った run 47665109793 では Home を押してから 2.7 秒で次に進んだが、run 47671954525 では録画でホーム画面が出た後も 5 秒の間に状態が変わらなかったため、
        // 待ちの上限は uiTestWaitTimeout にし、落ちた時に状態の値 (XCUIApplication.State の rawValue) を文言に出す
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate { _, _ in [.runningBackground, .runningBackgroundSuspended].contains(app.state) }, object: nil)
                ], timeout: uiTestWaitTimeout), .completed, "アプリが後ろに回らない: \(app.state.rawValue)")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: uiTestWaitTimeout), "アプリが前に戻らない")
        XCTAssertTrue(bacteriumCountRows(app: app).firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "前に戻った後に今日の菌の数の行が出ない")
        XCTAssertTrue(app.staticTexts["bacteria_departed"].exists, "前に戻った後に旅立った行が出ない")
        XCTAssertEqual(bacteriumCountRows(app: app).allElementsBoundByIndex.map(\.identifier), rowIdentifiersBefore, "同じ日のうちに前に戻ったのに一覧の菌が変わった")
    }
}
