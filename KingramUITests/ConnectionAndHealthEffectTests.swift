import XCTest

/// つながりの画面と健康への作用の画面の UI テスト。画面を開いて操作し、見本と見比べるためのスクリーンショットを添付する。
final class ConnectionAndHealthEffectTests: XCTestCase {
    /// 記録の無い状態で起動したアプリ
    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        return app
    }

    /// スクリーンショットを `name` の名前でテスト結果に残す。
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// つながりの画面は最初に先頭の食材 (ごぼう) を選んだ状態で開き、別の食材 (納豆) を押すと選んでいる食材が変わって道筋が光り直す。
    @MainActor
    func testConnectionHighlightsPathOfSelectedFood() {
        let app = launchApp()
        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))
        XCTAssertEqual(selectedFoodName.label, "ごぼう")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:inulin"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:live-natto-bacteria"].value as? String ?? "", "")
        attachScreenshot(app: app, name: "connection-1-burdock")

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:live-natto-bacteria"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:inulin"].value as? String ?? "", "")
        attachScreenshot(app: app, name: "connection-2-natto")

        app.swipeUp()
        attachScreenshot(app: app, name: "connection-3-natto-scrolled")
    }

    /// 健康への作用の画面は、つながりのタブの上の切り替えで開き、タイトルが「健康への作用」に変わる。
    /// 研究中の領域に「研究中」の印だけを出して数を出さず、研究中でない領域に数を出す。切り替えを戻すとつながりの画面に戻る。
    @MainActor
    func testHealthEffectShowsUnderStudyTagInsteadOfCount() {
        let app = launchApp()
        openTab(app: app, title: "つながり")
        let picker = app.segmentedControls["connection_page_picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: uiTestWaitTimeout), "つながりのタブに画面の切り替えが無い")
        tapUntilMatches(
            button: picker.buttons["健康への作用"],
            observed: navigationBar(app: app, title: "健康への作用"),
            condition: NSPredicate(format: "exists == true"),
            failureMessage: "切り替えを 3 回押してもタイトルが健康への作用に変わらない"
        )
        XCTAssertFalse(app.staticTexts["connection_selected_food_name"].exists, "健康への作用に切り替えたのにつながりの画面が残っている")
        for underStudyEffectID in ["blood-glucose", "cholesterol", "obesity", "mind-and-brain"] {
            XCTAssertTrue(app.staticTexts["health_effect_under_study_effect:kingram:\(underStudyEffectID)"].exists, "\(underStudyEffectID) に研究中の印が無い")
            XCTAssertFalse(app.staticTexts["health_effect_count_effect:kingram:\(underStudyEffectID)"].exists, "\(underStudyEffectID) に数が出ている")
        }
        let bowelMovementCount = app.staticTexts["health_effect_count_effect:kingram:bowel-movement"]
        XCTAssertTrue(bowelMovementCount.exists)
        XCTAssertEqual(bowelMovementCount.label, "0 匹")
        XCTAssertFalse(app.staticTexts["health_effect_under_study_effect:kingram:bowel-movement"].exists)
        attachScreenshot(app: app, name: "health-effect-1")

        tapUntilMatches(
            button: picker.buttons["つながり"],
            observed: navigationBar(app: app, title: "つながり"),
            condition: NSPredicate(format: "exists == true"),
            failureMessage: "切り替えを 3 回戻してもタイトルがつながりに戻らない"
        )
        XCTAssertTrue(app.staticTexts["connection_selected_food_name"].waitForExistence(timeout: uiTestWaitTimeout), "切り替えを戻してもつながりの画面が出ない")
    }
}
