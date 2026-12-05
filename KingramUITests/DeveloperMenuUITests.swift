import XCTest

/// 記録の画面のナビゲーションバーから開発者メニューを開き、見本の記録の出し入れと調整値の変更をする UI テスト。
final class DeveloperMenuUITests: XCTestCase {
    /// 開発者メニューの調整値を既定値に戻し、開いていなければ開いてから戻す。
    /// 調整値の上書きは端末の設定に残り、起動引数 `-inMemoryStore` では消えないため、ほかの UI テストに持ち越さないようにテストの初めと終わりで呼ぶ。
    @MainActor
    private func resetTuning(app: XCUIApplication) {
        let resetButton = app.buttons["developer_menu_reset_tuning"]
        if !resetButton.exists {
            // 記録のタブのナビゲーションバーのボタン。ほかのタブを開いた後は、タブごとのナビゲーションバーに同じ識別子のボタンが並ぶため、タブで絞る
            navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        }
        // 5 秒: CI の runner の Simulator でシートが出きるまでの余裕
        XCTAssertTrue(resetButton.waitForExistence(timeout: 5), "既定値に戻すボタンが無い")
        resetButton.tap()
    }

    /// ラベルの先頭の数 (「12 件」「340 匹」の 12・340)。
    private func leadingNumber(label: String) -> Int? {
        Int(label.prefix { $0.isNumber })
    }

    /// 見本の記録を 2 回入れても件数が変わらず、調整値「食物繊維 1 g あたりに集まる菌の数」を増やすと集めた菌の数が増え、既定値に戻すと元の数に戻り、
    /// 記録を全部消すと 0 件になり、「閉じる」で記録の画面に戻ることを確かめ、開発者メニューのスクリーンショットを添付する。
    @MainActor
    func testSampleRecordsAndTuning() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: 5), "記録の画面に開発者メニューを開くボタンが無い")
        resetTuning(app: app)

        let countIdentifiers = ["developer_menu_count_meals", "developer_menu_count_walks", "developer_menu_count_stools", "developer_menu_count_feelings"]
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, ["0 件", "0 件", "0 件", "0 件"])

        app.buttons["developer_menu_insert_sample_records"].tap()
        let countsAfterFirst = countIdentifiers.map { app.staticTexts[$0].label }
        XCTAssertTrue(countsAfterFirst.allSatisfy { (leadingNumber(label: $0) ?? 0) > 0 }, "見本の記録が入っていない: \(countsAfterFirst)")
        app.buttons["developer_menu_insert_sample_records"].tap()
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, countsAfterFirst, "2 回入れると件数が変わった")

        let collected = app.staticTexts["developer_menu_collected_bacteria"]
        let collectedBefore = leadingNumber(label: collected.label) ?? 0
        XCTAssertGreaterThan(collectedBefore, 0, "集めた菌の数が出ていない: \(collected.label)")
        // 1 番目のボタンが減らす、2 番目のボタンが増やす (ボタンの名前は端末の言語で変わるため、順で選ぶ)
        app.steppers["developer_menu_tuning_bacteriaPerFiberGram"].buttons.element(boundBy: 1).tap()
        XCTAssertGreaterThan(leadingNumber(label: collected.label) ?? 0, collectedBefore, "調整値を増やしても集めた菌の数が増えない: \(collected.label)")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.buttons["developer_menu_reset_tuning"].tap()
        XCTAssertEqual(leadingNumber(label: collected.label) ?? 0, collectedBefore, "既定値に戻しても集めた菌の数が戻らない: \(collected.label)")

        app.buttons["developer_menu_delete_all_records"].tap()
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, ["0 件", "0 件", "0 件", "0 件"])
        // 失敗してもテストは止まらずここまで進むため (continueAfterFailure の既定は true)、ほかの UI テストに上書きを持ち越さない
        resetTuning(app: app)

        app.buttons["developer_menu_close"].tap()
        // 5 秒: CI の runner の Simulator でシートが閉じきるまでの余裕
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: 5), "閉じた後に記録の画面に戻らない")
        XCTAssertFalse(app.buttons["developer_menu_reset_tuning"].exists, "閉じても開発者メニューが残っている")
    }

    /// `identifier` を持つ要素 (種類を問わない) の数。記録の画面の行は Text と HStack のどちらに付くかを問わず数えるため
    @MainActor
    private func elementCount(app: XCUIApplication, identifier: String) -> Int {
        app.descendants(matching: .any).matching(identifier: identifier).count
    }

    /// 開発者メニューを開いて見本の記録を入れ、閉じて記録の画面に戻る。
    @MainActor
    private func insertSampleRecords(app: XCUIApplication) {
        let insertButton = app.buttons["developer_menu_insert_sample_records"]
        if !insertButton.exists {
            // 記録のタブのナビゲーションバーのボタン (resetTuning と同じ理由でタブで絞る)
            navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        }
        // 5 秒: CI の runner の Simulator でシートが出きるまでの余裕
        XCTAssertTrue(insertButton.waitForExistence(timeout: 5), "見本の記録を入れるボタンが無い")
        insertButton.tap()
        app.buttons["developer_menu_close"].tap()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: 5), "閉じた後に記録の画面に戻らない")
    }

    /// 記録の画面の一覧を上へなぞり、`identifier` の要素が出るまで探す。一覧は画面に出た行だけを要素にするため、下の節の行はなぞらないと見つからない
    @MainActor
    private func scrollToElement(app: XCUIApplication, identifier: String) -> Bool {
        let element = app.descendants(matching: .any)[identifier]
        // 4 回: 今日の見本 (食べたもの 4 件・歩いた・お通じ) の一覧が、画面 3 枚分より短いため
        for _ in 0..<4 where !element.exists {
            app.swipeUp()
        }
        return element.exists
    }

    /// 開発者メニューで見本の記録を入れると、記録の画面の今日の一覧に食べたもの・歩いた・お通じの行が出て、
    /// もう 1 回入れても一覧の上の食べたものの行の数が変わらないことを確かめ、スクリーンショットを添付する。
    @MainActor
    func testSampleRecordsAppearOnRecordScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: 5), "記録の画面に開発者メニューを開くボタンが無い")
        XCTAssertEqual(elementCount(app: app, identifier: "record_meal_row"), 0, "記録が無いのに食べたものの行がある")

        insertSampleRecords(app: app)
        // 15 秒: 記録の画面の要素を探す待ち (RecordScreenTests と同じ。CI の runner で要素を探すだけで 9 秒かかった回があった)
        XCTAssertTrue(app.descendants(matching: .any)["record_meal_row"].waitForExistence(timeout: 15), "見本を入れても記録の画面に食べたものの行が出ない")
        let mealRowCount = elementCount(app: app, identifier: "record_meal_row")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu-sample-records-on-record-screen"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(scrollToElement(app: app, identifier: "record_walk_row"), "見本を入れても記録の画面に歩いた行が出ない")
        XCTAssertTrue(scrollToElement(app: app, identifier: "record_stool_row"), "見本を入れても記録の画面にお通じの行が出ない")

        insertSampleRecords(app: app)
        // 4 回: 上と同じく画面 3 枚分より短い一覧の先頭まで戻すため
        for _ in 0..<4 {
            app.swipeDown()
        }
        XCTAssertTrue(app.descendants(matching: .any)["record_meal_row"].waitForExistence(timeout: 15), "2 回目を入れた後に食べたものの行が出ない")
        XCTAssertEqual(elementCount(app: app, identifier: "record_meal_row"), mealRowCount, "2 回入れると記録の画面の食べたものの行の数が変わった")
    }

    /// 見本の記録を入れて菌の画面の合計を読み、開発者メニューで調整値「食物繊維 1 g あたりに集まる菌の数」を増やすと、菌の画面の合計が増えることを確かめる。
    @MainActor
    func testTuningChangesBacteriaScreenTotal() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: 5), "記録の画面に開発者メニューを開くボタンが無い")
        resetTuning(app: app)
        insertSampleRecords(app: app)

        openTab(app: app, title: "菌")
        let total = app.descendants(matching: .any)["bacteria_total"]
        XCTAssertTrue(total.waitForExistence(timeout: 5), "菌の画面の合計が出ない")
        let totalBefore = leadingNumber(label: total.label) ?? 0
        XCTAssertGreaterThan(totalBefore, 0, "見本を入れても菌の画面の合計が 0: \(total.label)")

        openTab(app: app, title: "記録")
        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        let stepper = app.steppers["developer_menu_tuning_bacteriaPerFiberGram"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 5), "調整値の行が無い")
        // 1 番目のボタンが減らす、2 番目のボタンが増やす (ボタンの名前は端末の言語で変わるため、順で選ぶ)
        stepper.buttons.element(boundBy: 1).tap()
        app.buttons["developer_menu_close"].tap()

        openTab(app: app, title: "菌")
        XCTAssertTrue(total.waitForExistence(timeout: 5), "菌の画面の合計が出ない")
        XCTAssertGreaterThan(leadingNumber(label: total.label) ?? 0, totalBefore, "調整値を増やしても菌の画面の合計が増えない: \(total.label)")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu-tuning-on-bacteria-screen"
        attachment.lifetime = .keepAlways
        add(attachment)

        // ほかの UI テストに上書きを持ち越さない (continueAfterFailure の既定は true で、失敗してもここまで進む)
        openTab(app: app, title: "記録")
        resetTuning(app: app)
    }
}
