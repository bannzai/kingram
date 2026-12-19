import XCTest

/// 記録の画面のナビゲーションバーから開発者メニューを開き、見本の記録の出し入れと調整値の変更をする UI テスト。
final class DeveloperMenuUITests: XCTestCase {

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
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        resetTuning(app: app)

        let countIdentifiers = ["developer_menu_count_meals", "developer_menu_count_walks", "developer_menu_count_stools", "developer_menu_count_feelings"]
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, ["0 件", "0 件", "0 件", "0 件"])

        insertSampleRecordsInDeveloperMenu(app: app)
        let countsAfterFirst = countIdentifiers.map { app.staticTexts[$0].label }
        XCTAssertTrue(countsAfterFirst.allSatisfy { (leadingNumber(label: $0) ?? 0) > 0 }, "見本の記録が入っていない: \(countsAfterFirst)")
        app.buttons["developer_menu_insert_sample_records"].tap()
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, countsAfterFirst, "2 回入れると件数が変わった")

        let collected = app.staticTexts["developer_menu_collected_bacteria"]
        let collectedLabelBefore = collected.label
        let collectedBefore = leadingNumber(label: collectedLabelBefore) ?? 0
        XCTAssertGreaterThan(collectedBefore, 0, "集めた菌の数が出ていない: \(collected.label)")
        increaseBacteriaPerFiberGramInDeveloperMenu(app: app)
        XCTAssertGreaterThan(leadingNumber(label: collected.label) ?? 0, collectedBefore, "調整値を増やしても集めた菌の数が増えない: \(collected.label)")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu"
        attachment.lifetime = .keepAlways
        add(attachment)

        tapUntilMatches(
            button: app.buttons["developer_menu_reset_tuning"],
            observed: collected,
            condition: NSPredicate(format: "label == %@", collectedLabelBefore),
            failureMessage: "既定値に戻すボタンを 3 回押しても集めた菌の数が戻らない"
        )

        tapUntilMatches(
            button: app.buttons["developer_menu_delete_all_records"],
            observed: app.staticTexts["developer_menu_count_meals"],
            condition: NSPredicate(format: "label == %@", "0 件"),
            failureMessage: "記録を全部消すボタンを 3 回押しても食べたものが 0 件にならない"
        )
        XCTAssertEqual(countIdentifiers.map { app.staticTexts[$0].label }, ["0 件", "0 件", "0 件", "0 件"])
        // 失敗してもテストは止まらずここまで進むため (continueAfterFailure の既定は true)、ほかの UI テストに上書きを持ち越さない
        resetTuning(app: app)

        closeDeveloperMenu(app: app)
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "閉じた後に記録の画面に戻らない")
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
            openDeveloperMenu(app: app, navigationBarTitle: "記録")
        }
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "閉じた後に記録の画面に戻らない")
    }

    /// 記録の画面の一覧を上へなぞり、`identifier` の要素が出るまで探す。一覧は画面に出た行だけを要素にするため、下の節の行はなぞらないと見つからない
    @MainActor
    private func scrollToElement(app: XCUIApplication, identifier: String) -> Bool {
        let element = app.descendants(matching: .any)[identifier]
        // 4 回: 今日の見本 (食べたもの 4 件・歩いた・うんち) の一覧が、画面 3 枚分より短いため
        for _ in 0..<4 where !element.exists {
            app.swipeUp()
        }
        return element.exists
    }

    /// 開発者メニューで見本の記録を入れると、記録の画面の今日の一覧に食べたもの・歩いた・うんちの行が出て、
    /// もう 1 回入れても一覧の上の食べたものの行の数が変わらないことを確かめ、スクリーンショットを添付する。
    @MainActor
    func testSampleRecordsAppearOnRecordScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        XCTAssertEqual(elementCount(app: app, identifier: "record_meal_row"), 0, "記録が無いのに食べたものの行がある")

        insertSampleRecords(app: app)
        XCTAssertTrue(app.descendants(matching: .any)["record_meal_row"].waitForExistence(timeout: uiTestWaitTimeout), "見本を入れても記録の画面に食べたものの行が出ない")
        let mealRowCount = elementCount(app: app, identifier: "record_meal_row")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu-sample-records-on-record-screen"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(scrollToElement(app: app, identifier: "record_walk_row"), "見本を入れても記録の画面に歩いた行が出ない")
        XCTAssertTrue(scrollToElement(app: app, identifier: "record_stool_row"), "見本を入れても記録の画面にうんちの行が出ない")

        insertSampleRecords(app: app)
        // 4 回: 上と同じく画面 3 枚分より短い一覧の先頭まで戻すため
        for _ in 0..<4 {
            app.swipeDown()
        }
        XCTAssertTrue(app.descendants(matching: .any)["record_meal_row"].waitForExistence(timeout: uiTestWaitTimeout), "2 回目を入れた後に食べたものの行が出ない")
        XCTAssertEqual(elementCount(app: app, identifier: "record_meal_row"), mealRowCount, "2 回入れると記録の画面の食べたものの行の数が変わった")
    }

    /// 開発者メニューに、腸内SNS の投稿を作るモデルを選ぶ欄と、Private Cloud Compute を使えるかの説明が出ることを確かめ、スクリーンショットを添付する。
    @MainActor
    func testGutPostModelPickerAppears() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")

        let picker = app.descendants(matching: .any)["developer_menu_gut_post_model"]
        let privateCloudComputeNote = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Private Cloud Compute")).firstMatch
        // 6 回: 投稿を作るモデルの欄は記録・集めた菌・調整値・日付の変化の 4 つの節の下にある。節ごとに 1 回なぞれば届く見込みに、2 回の余裕を足した。
        // 説明は欄の下にあり、欄が画面の下の端に出た時は画面の外に残るため、説明が出るまでなぞる
        for _ in 0..<6 where !(picker.exists && privateCloudComputeNote.exists) {
            app.swipeUp()
        }
        XCTAssertTrue(picker.exists, "開発者メニューに投稿を作るモデルの欄が無い")
        XCTAssertTrue(privateCloudComputeNote.exists, "投稿を作るモデルの欄に Private Cloud Compute の説明が無い")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu-gut-post-model"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 見本の記録を入れて菌の画面の今日の菌の行を数え、開発者メニューで調整値「食物繊維 1 g あたりに集まる菌の数」を 0 まで減らすと、
    /// 食物繊維だけで集まる菌の行が菌の画面から消える (アプリを作り直さずに菌の画面に効く) ことを確かめる。
    /// 菌の画面は菌の個数を数字で出さない (issue #121) ため、合計の数ではなく、0 匹になった菌の行が出なくなることで見る
    @MainActor
    func testTuningChangesBacteriaScreenRows() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        resetTuning(app: app)
        insertSampleRecords(app: app)

        openTab(app: app, title: "菌")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "bacteria_count_"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "見本を入れても菌の画面に菌の行が出ない")
        let rowCountBefore = rows.count

        openTab(app: app, title: "記録")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        let stepper = app.steppers["developer_menu_tuning_bacteriaPerFiberGram"]
        XCTAssertTrue(stepper.waitForExistence(timeout: uiTestWaitTimeout), "調整値の行が無い")
        // 1 番目のボタンが減らす (ボタンの名前は端末の言語で変わるため、順で選ぶ)。下限の 0 で押せなくなるまで押す
        let decreaseButton = stepper.buttons.element(boundBy: 0)
        // 16 回: 既定値の 4 (Tuning.json) を 0.5 刻みで 0 にする 8 回の倍。押した後の反映が遅れて 1 回で 2 段減っても、押せなくなる前に打ち切らないため
        for _ in 0..<16 where decreaseButton.isEnabled {
            decreaseButton.tap()
        }
        XCTAssertFalse(decreaseButton.isEnabled, "調整値を下限の 0 まで減らせない")
        closeDeveloperMenu(app: app)

        openTab(app: app, title: "菌")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: uiTestWaitTimeout) || app.staticTexts["bacteria_no_bacteria_message"].exists, "菌の画面が出ない")
        XCTAssertLessThan(rows.count, rowCountBefore, "食物繊維で集まる菌の数を 0 にしても、菌の画面の菌の行が減らない")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "developer-menu-tuning-on-bacteria-screen"
        attachment.lifetime = .keepAlways
        add(attachment)

        // ほかの UI テストに上書きを持ち越さない (continueAfterFailure の既定は true で、失敗してもここまで進む)
        openTab(app: app, title: "記録")
        resetTuning(app: app)
    }
}
