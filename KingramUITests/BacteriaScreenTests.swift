import XCTest

/// 菌の画面の UI テスト。記録が無い状態と、見本の記録がある状態 (今日・1 週間) で画面を開き、スクリーンショットを添付する。
final class BacteriaScreenTests: XCTestCase {
    /// 菌のタブを押して菌の画面を出す。
    @MainActor
    private func openBacteriaScreen(app: XCUIApplication) {
        let tab = app.buttons["tab_bacteria"]
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (LaunchTests と同じ)
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "菌のタブが無い")
        tab.tap()
        XCTAssertTrue(app.staticTexts["screen_title_bacteria"].waitForExistence(timeout: 5), "菌の画面が出ない")
    }

    /// 画面のスクリーンショットを `name` でテスト結果に添付する。
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 記録が無い時は、合計が 0 匹で、菌ごとの数の一覧と旅立った行の代わりに記録を促す 1 行が出る。
    @MainActor
    func testEmptyStateShowsPromptLine() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        openBacteriaScreen(app: app)
        XCTAssertTrue(app.staticTexts["bacteria_empty_message"].waitForExistence(timeout: 5), "記録を促す 1 行が出ない")
        XCTAssertTrue(app.descendants(matching: .any)["bacteria_total"].label.hasPrefix("0"), "記録が無いのに合計が 0 匹でない")
        XCTAssertFalse(app.descendants(matching: .any)["bacteria_count_bacterium:genus:bifidobacterium"].exists, "記録が無いのに菌の数の行が出た")
        XCTAssertFalse(app.staticTexts["bacteria_departed"].exists, "お通じが無いのに旅立った行が出た")
        attachScreenshot(app: app, name: "bacteria-1-empty")
    }

    /// 見本の記録がある時は、今日の菌ごとの数の一覧とお通じで旅立った行が出る。1 週間に切り替えると合計が増える。
    @MainActor
    func testRecordsShowCountsAndDepartureForTodayAndWeek() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-sampleRecords"]
        app.launch()
        openBacteriaScreen(app: app)
        // 見本の記録の今日の朝のごぼうは、イヌリンからビフィズス菌に届く
        XCTAssertTrue(app.descendants(matching: .any)["bacteria_count_bacterium:genus:bifidobacterium"].waitForExistence(timeout: 5), "今日の菌の数の行が出ない")
        XCTAssertTrue(app.staticTexts["bacteria_departed"].exists, "今日のお通じで旅立った行が出ない")
        XCTAssertFalse(app.staticTexts["bacteria_empty_message"].exists, "記録があるのに記録を促す 1 行が出た")
        let todayTotal = Int(app.descendants(matching: .any)["bacteria_total"].label.prefix { $0.isNumber }) ?? 0
        XCTAssertGreaterThan(todayTotal, 0)
        attachScreenshot(app: app, name: "bacteria-2-today")

        app.buttons["1 週間"].tap()
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate { _, _ in
                            (Int(app.descendants(matching: .any)["bacteria_total"].label.prefix { $0.isNumber }) ?? 0) > todayTotal
                        }, object: nil)
                ], timeout: 5), .completed,
            "1 週間に切り替えても合計が今日より増えない")
        XCTAssertTrue(app.staticTexts["bacteria_departed"].label.hasPrefix("この 1 週間"), "1 週間の旅立った行が出ない")
        attachScreenshot(app: app, name: "bacteria-3-week")
    }

    /// アプリを後ろに回して前に戻した時 (期間を読み直す時) も、今日の一覧と旅立った行が出たまま、合計が変わらない。
    @MainActor
    func testReturningToForegroundKeepsTodayCounts() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-sampleRecords"]
        app.launch()
        openBacteriaScreen(app: app)
        XCTAssertTrue(app.descendants(matching: .any)["bacteria_count_bacterium:genus:bifidobacterium"].waitForExistence(timeout: 5), "今日の菌の数の行が出ない")
        let totalBefore = app.descendants(matching: .any)["bacteria_total"].label
        XCUIDevice.shared.press(.home)
        // 5 秒: CI の runner の Simulator でホーム画面に移るまでの余裕 (起動の待ちと同じ)
        // 後ろに回ったアプリは、すぐに止められて runningBackgroundSuspended になることがあるため、前に出ていないことを待つ
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate { _, _ in [.runningBackground, .runningBackgroundSuspended].contains(app.state) }, object: nil)
                ], timeout: 5), .completed, "アプリが後ろに回らない")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "アプリが前に戻らない")
        XCTAssertTrue(app.descendants(matching: .any)["bacteria_count_bacterium:genus:bifidobacterium"].waitForExistence(timeout: 5), "前に戻った後に今日の菌の数の行が出ない")
        XCTAssertTrue(app.staticTexts["bacteria_departed"].exists, "前に戻った後に旅立った行が出ない")
        XCTAssertEqual(app.descendants(matching: .any)["bacteria_total"].label, totalBefore, "同じ日のうちに前に戻ったのに合計が変わった")
    }
}
