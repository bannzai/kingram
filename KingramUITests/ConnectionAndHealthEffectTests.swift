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

    /// 記録の無い時、つながりの画面は最初に先頭の食材 (ごぼう) を選んだ状態で開き、別の食材 (納豆) を押すと選んでいる食材が変わって道筋が光り直す。
    /// 道筋に入らない要素は薄くなる。今週集めた菌のカードは 0 種類で、押せない。
    @MainActor
    func testConnectionHighlightsPathOfSelectedFood() {
        let app = launchApp()
        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))
        XCTAssertEqual(selectedFoodName.label, "ごぼう")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:inulin"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:live-natto-bacteria"].value as? String, "薄い")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:species:bacillus-subtilis"].value as? String, "薄い")
        let collected = app.buttons["connection_collected_bacteria"]
        XCTAssertTrue(collected.exists, "今週集めた菌のカードが無い")
        XCTAssertTrue(collected.label.hasPrefix("今週集めた菌 0 / "), "記録が無いのに集めた菌が 0 種類でない: \(collected.label)")
        XCTAssertFalse(collected.isEnabled, "今週食べたものが無いのにカードが押せる")
        attachScreenshot(app: app, name: "connection-1-burdock")

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:live-natto-bacteria"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:inulin"].value as? String, "薄い")
        attachScreenshot(app: app, name: "connection-2-natto")

        app.swipeUp()
        attachScreenshot(app: app, name: "connection-3-natto-scrolled")
    }

    /// 今週食べたものがある時も、つながりの画面は先頭の食材 (ごぼう) を選んだ状態で開き、今週集めた菌の種類の数を出す。
    /// カードを押すと今週食べたものからたどる道筋が光り、食材はどれも選択済みと読み上げない。食材を押すとその食材だけが選択済みになり、カードを押すと今週食べたものの道筋に戻る。
    @MainActor
    func testConnectionShowsPathsOfEatenFoodsAndCollectedKinds() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        // 菌の増え方の調整値を 0 に上書きしたままだと、集めた菌が 0 種類になり下の確認が落ちるため
        resetTuning(app: app)
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)

        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))
        XCTAssertEqual(selectedFoodName.label, "ごぼう", "今週食べたものがある時も、先頭の食材を選んだ状態で開く")
        let collected = app.buttons["connection_collected_bacteria"]
        XCTAssertTrue(collected.isEnabled, "今週食べたものがあるのにカードが押せない")
        XCTAssertFalse(collected.isSelected, "開いただけでカードが選ばれている")
        collected.tap()
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今週食べたもの"), "カードを押しても今週食べたものからたどる状態にならない: \(selectedFoodName.label)")
        XCTAssertTrue(collected.isSelected, "今週食べたものからたどっているのにカードが選ばれていない")
        let selectedFoods = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND isSelected == true", "connection_food_"))
        XCTAssertEqual(selectedFoods.count, 0, "今週食べたものからたどっているのに、選択済みと読み上げる食材がある")
        XCTAssertGreaterThan(
            Int(collected.label.components(separatedBy: " / ").first?.split(separator: " ").last ?? "") ?? 0, 0, "見本の記録を入れても集めた菌が 0 種類: \(collected.label)")
        XCTAssertGreaterThan(
            app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND value == %@", "connection_node_bacterium:", "光っている")).count, 0,
            "今週食べたものから菌に届く道筋が光っていない")
        attachScreenshot(app: app, name: "connection-4-eaten")

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        XCTAssertFalse(collected.isSelected, "食材を選んだのにカードが選ばれたまま")
        XCTAssertEqual(selectedFoods.allElementsBoundByIndex.map(\.identifier), ["connection_food_food:mext-8-2023:04046"], "選んだ食材だけが選択済みでない")
        collected.tap()
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今週食べたもの"), "カードを押しても今週食べたものからたどる状態に戻らない: \(selectedFoodName.label)")
    }

    /// 1 週間前を「今週」として開いたままのつながりの画面 (開いたまま日をまたいだ状態) は、日付が変わった通知が届いた時と、アプリが前に戻った時に、
    /// 今日を末尾にした 1 週間で今週食べたものを数え直す。見本の 1 週間 (今日から 6 日前まで) は 1 週間前の週 (13 日前から 7 日前まで) に入らず、
    /// その間は今週食べたものからたどれないため先頭の食材 (ごぼう) を出し、数え直すと今週食べたものからたどる状態に戻る
    @MainActor
    func testConnectionRecountsWeekAfterDateChangeAndReturningToForeground() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))
        app.buttons["connection_collected_bacteria"].tap()
        let thisWeekLabel = selectedFoodName.label
        XCTAssertTrue(thisWeekLabel.hasPrefix("今週食べたもの"), "カードを押しても今週食べたものからたどる状態にならない: \(thisWeekLabel)")

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "つながり",
            identifier: "developer_menu_keep_connection_screen_on_previous_week",
            observed: selectedFoodName,
            condition: NSPredicate(format: "label == %@", "ごぼう"),
            failureMessage: "開発者メニューで 1 週間前に開いたままにしても、今週食べたものが無い時の先頭の食材にならない"
        )
        tapDeveloperMenuButton(
            app: app,
            screenTitle: "つながり",
            identifier: "developer_menu_post_significant_time_change",
            observed: selectedFoodName,
            condition: NSPredicate(format: "label == %@", thisWeekLabel),
            failureMessage: "日付が変わった通知が届いても今週を数え直さない"
        )

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "つながり",
            identifier: "developer_menu_keep_connection_screen_on_previous_week",
            observed: selectedFoodName,
            condition: NSPredicate(format: "label == %@", "ごぼう"),
            failureMessage: "開発者メニューで 1 週間前に開いたままにしても、今週食べたものが無い時の先頭の食材にならない"
        )
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", thisWeekLabel), object: selectedFoodName)], timeout: uiTestWaitTimeout)
                == .completed,
            "前に戻っても今週を数え直さない: \(selectedFoodName.label)")
    }

    /// 健康への作用の画面は、つながりのタブの上の切り替えで開き、タイトルが「健康への作用」に変わる。
    /// 10 領域の全てに数を出し、「研究中」の印はどこにも出ない。切り替えを戻すとつながりの画面に戻る。
    @MainActor
    func testHealthEffectShowsCountForEveryEffect() {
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
        for effectID in ["digestion", "bowel-movement", "immunity", "inflammation", "gut-barrier", "vitamins", "blood-glucose", "cholesterol", "obesity", "mind-and-brain"] {
            let count = app.staticTexts["health_effect_count_effect:kingram:\(effectID)"]
            XCTAssertTrue(count.exists, "\(effectID) に数が出ていない")
            XCTAssertEqual(count.label, "0 匹")
        }
        // matching で要素そのもののラベルを見る。containing は条件に合う子孫を持つ要素を探すため、子孫の無い Text では「研究中」が出ていても当たらない
        // (https://developer.apple.com/documentation/xcuiautomation/xcuielementquery/containing(_:) )
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "研究中")).firstMatch.exists, "「研究中」が出ている")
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
