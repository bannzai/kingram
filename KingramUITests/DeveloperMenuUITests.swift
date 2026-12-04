import XCTest

/// 記録の画面のナビゲーションバーから開発者メニューを開き、見本の記録の出し入れと調整値の変更をする UI テスト。
final class DeveloperMenuUITests: XCTestCase {
    /// 開発者メニューの調整値を既定値に戻し、開いていなければ開いてから戻す。
    /// 調整値の上書きは端末の設定に残り、起動引数 `-inMemoryStore` では消えないため、ほかの UI テストに持ち越さないようにテストの初めと終わりで呼ぶ。
    @MainActor
    private func resetTuning(app: XCUIApplication) {
        let resetButton = app.buttons["developer_menu_reset_tuning"]
        if !resetButton.exists {
            app.buttons["developer_menu_open"].tap()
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
}
