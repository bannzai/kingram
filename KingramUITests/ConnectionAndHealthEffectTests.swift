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

    /// 記録の無い時、つながりの画面は最初に先頭の食材 (ごぼう) を選んだ状態で開き (集めた菌からの道筋が無いため)、別の食材 (納豆) を押すと選んでいる食材が変わって道筋が光り直す。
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

    /// issue #171 で足した線をたどれる。納豆を押すとイソフラボン → エクオールをつくる菌 → エクオールが光り、さば (食物繊維の無い青魚) を押すと
    /// オメガ3 脂肪酸 → ロゼブリア → 酪酸が光る。腸内細菌の段に足した 7 種類が並ぶことをスクリーンショットで見る。
    @MainActor
    func testFoodsAddedInIssue171LightTheirPaths() {
        let app = launchApp()
        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:isoflavone"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:species:slackia-isoflavoniconvertens"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_metabolite:kingram:equol"].value as? String, "光っている")
        attachScreenshot(app: app, name: "connection-issue171-natto")

        app.buttons["connection_food_food:mext-8-2023:10154"].tap()
        XCTAssertEqual(selectedFoodName.label, "さば")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:omega-3-fatty-acid"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:genus:roseburia"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_metabolite:kingram:butyrate"].value as? String, "光っている")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:species:slackia-isoflavoniconvertens"].value as? String, "薄い")
        attachScreenshot(app: app, name: "connection-issue171-mackerel")
        app.swipeUp()
        attachScreenshot(app: app, name: "connection-issue171-mackerel-scrolled")
    }

    /// 食物繊維の種類が違う食材は、光る道筋が違う。押麦 (水溶性が多い) を押すと水溶性食物繊維が光って不溶性食物繊維は薄く、
    /// キャベツ (不溶性が多い) を押すとその逆になる。食物繊維のカードに、成分表の種類ごとの量 (水溶性・不溶性) が出る。
    @MainActor
    func testFoodsWithDifferentFiberTypesLightDifferentPaths() {
        let app = launchApp()
        openTab(app: app, title: "つながり")
        let selectedFoodName = app.staticTexts["connection_selected_food_name"]
        XCTAssertTrue(selectedFoodName.waitForExistence(timeout: uiTestWaitTimeout))
        let soluble = app.staticTexts["connection_node_nutrient:kingram:soluble-fiber"]
        let insoluble = app.staticTexts["connection_node_nutrient:kingram:insoluble-fiber"]
        let fiberCard = app.descendants(matching: .any)["connection_fiber_card"]

        app.buttons["connection_food_food:mext-8-2023:01006"].tap()
        XCTAssertEqual(selectedFoodName.label, "押麦")
        XCTAssertEqual(soluble.value as? String, "光っている")
        XCTAssertEqual(insoluble.value as? String, "薄い")
        XCTAssertTrue(fiberCard.label.contains("水溶性") && fiberCard.label.contains("4.3 g"), "食物繊維のカードに水溶性の量が出ない: \(fiberCard.label)")
        attachScreenshot(app: app, name: "connection-6-barley")
        // 食物繊維のカードは 5 段の道筋の下にあり、最初の画面に収まらないため、押せる位置に来るまで送ってから撮る。
        // 5 回: 道筋の 5 段は画面 2 つ分ほどの高さで、1 回の swipeUp で送れる量より十分多い回数にした
        for _ in 0..<5 where !fiberCard.isHittable {
            app.swipeUp()
        }
        attachScreenshot(app: app, name: "connection-6-barley-fiber-card")

        app.buttons["connection_food_food:mext-8-2023:06061"].tap()
        XCTAssertEqual(selectedFoodName.label, "キャベツ")
        XCTAssertEqual(soluble.value as? String, "薄い")
        XCTAssertEqual(insoluble.value as? String, "光っている")
        XCTAssertTrue(fiberCard.label.contains("不溶性") && fiberCard.label.contains("1.4 g"), "食物繊維のカードに不溶性の量が出ない: \(fiberCard.label)")
        attachScreenshot(app: app, name: "connection-7-cabbage")
    }

    /// 今週食べたものがある時、つながりの画面は今週の「集めた菌」を選んだ状態で開き、食べたものの全てからの道筋が光る。食材はどれも選択済みと読み上げない。
    /// 今日に切り替えると、今日食べたものだけからの道筋と種類の数に変わる。食材を押すとその食材だけが選択済みになり、カードを押しても、期間を切り替えても、集めた菌に戻る。
    @MainActor
    func testConnectionOpensOnCollectedBacteriaAndSwitchesPeriod() {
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
        let collected = app.buttons["connection_collected_bacteria"]
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今週食べたもの"), "開いた時に今週集めた菌を選んでいない: \(selectedFoodName.label)")
        XCTAssertTrue(collected.isSelected, "開いた時に集めた菌のカードが選ばれていない")
        XCTAssertTrue(collected.label.hasPrefix("今週集めた菌 "), "カードの期間が今週でない: \(collected.label)")
        XCTAssertFalse(collected.label.hasPrefix("今週集めた菌 0 / "), "見本の記録を入れても集めた菌が 0 種類: \(collected.label)")
        /// カードの「集めた菌 N / 9 種類」の N を返す
        func collectedKindCount() -> Int? {
            collected.label.firstMatch(of: /集めた菌 (\d+) \//).flatMap { Int($0.1) }
        }
        let weekKindCount = collectedKindCount() ?? 0
        let selectedFoods = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND isSelected == true", "connection_food_"))
        XCTAssertEqual(selectedFoods.count, 0, "集めた菌からたどっているのに、選択済みと読み上げる食材がある")
        // 納豆菌は、見本では今日より前に食べた納豆からだけ届く
        let nattoBacterium = app.staticTexts["connection_node_bacterium:species:bacillus-subtilis"]
        XCTAssertEqual(nattoBacterium.value as? String, "光っている", "今週食べた納豆からの道筋が光っていない")
        attachScreenshot(app: app, name: "connection-4-week")

        app.segmentedControls["connection_collected_period"].buttons["今日"].tap()
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今日食べたもの"), "今日に切り替えても今日食べたものからたどらない: \(selectedFoodName.label)")
        XCTAssertTrue(collected.label.hasPrefix("今日集めた菌 "), "カードの期間が今日に変わらない: \(collected.label)")
        XCTAssertTrue(collected.isSelected, "今日に切り替えるとカードの選択が外れる")
        // 見本では、今日食べたものから届く菌は 1 種類以上あり、今週の全部より少ない (納豆菌は今日の分から届かない)
        XCTAssertTrue((1..<weekKindCount).contains(collectedKindCount() ?? 0), "種類の数が今日食べたものだけから求めた数でない: 今週 \(weekKindCount) 種類、今日 \(collected.label)")
        XCTAssertEqual(nattoBacterium.value as? String, "薄い", "今日食べていない納豆からの道筋が光っている")
        XCTAssertEqual(app.staticTexts["connection_node_nutrient:kingram:inulin"].value as? String, "光っている", "今日食べたごぼうからの道筋が光っていない")
        attachScreenshot(app: app, name: "connection-5-today")

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        XCTAssertFalse(collected.isSelected, "食材を選んだのにカードが選ばれたまま")
        XCTAssertEqual(selectedFoods.allElementsBoundByIndex.map(\.identifier), ["connection_food_food:mext-8-2023:04046"], "選んだ食材だけが選択済みでない")
        collected.tap()
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今日食べたもの"), "カードを押しても集めた菌からたどる状態に戻らない: \(selectedFoodName.label)")

        app.buttons["connection_food_food:mext-8-2023:04046"].tap()
        XCTAssertEqual(selectedFoodName.label, "納豆")
        app.segmentedControls["connection_collected_period"].buttons["今週"].tap()
        XCTAssertTrue(selectedFoodName.label.hasPrefix("今週食べたもの"), "食材を選んだまま期間を切り替えても集めた菌に戻らない: \(selectedFoodName.label)")
        XCTAssertTrue(collected.isSelected, "期間を切り替えてもカードが選ばれない")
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
        let thisWeekLabel = selectedFoodName.label
        XCTAssertTrue(thisWeekLabel.hasPrefix("今週食べたもの"), "開いた時に今週食べたものからたどる状態にならない: \(thisWeekLabel)")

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
    /// 10 領域の全てが並び、菌の個数 (数字と「匹」) と「研究中」の印はどこにも出ない。領域を押すと、どの菌も「まだいません」で、つながる食べ物をまだ食べていないと出る。切り替えを戻すとつながりの画面に戻る。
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
            let row = app.buttons["health_effect_row_effect:kingram:\(effectID)"]
            XCTAssertTrue(row.exists, "\(effectID) の行が無い")
            XCTAssertNil(row.label.firstMatch(of: /[0-9０-９]/), "\(effectID) に数字が出ている: \(row.label)")
        }
        // matching で要素そのもののラベルを見る。containing は条件に合う子孫を持つ要素を探すため、子孫の無い Text では「研究中」が出ていても当たらない
        // (https://developer.apple.com/documentation/xcuiautomation/xcuielementquery/containing(_:) )
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "研究中")).firstMatch.exists, "「研究中」が出ている")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "匹")).firstMatch.exists, "「匹」が出ている")
        attachScreenshot(app: app, name: "health-effect-1")
        app.buttons["health_effect_row_effect:kingram:digestion"].tap()
        let bacteria = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "health_effect_bacterium_effect:kingram:digestion_"))
        XCTAssertTrue(bacteria.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "押しても内訳が開かない")
        for label in bacteria.allElementsBoundByIndex.map(\.label) {
            XCTAssertTrue(label.contains("まだいません"), "記録が無いのに「まだいません」でない菌がある: \(label)")
            XCTAssertTrue(label.contains("つながる食べ物は 今週はまだ食べていません"), "記録が無いのに食べたものが出ている: \(label)")
        }
        attachScreenshot(app: app, name: "health-effect-3-opened-without-records")

        tapUntilMatches(
            button: picker.buttons["つながり"],
            observed: navigationBar(app: app, title: "つながり"),
            condition: NSPredicate(format: "exists == true"),
            failureMessage: "切り替えを 3 回戻してもタイトルがつながりに戻らない"
        )
        XCTAssertTrue(app.staticTexts["connection_selected_food_name"].waitForExistence(timeout: uiTestWaitTimeout), "切り替えを戻してもつながりの画面が出ない")
    }

    /// 健康への作用の領域を押すと、菌ごとの多さと、その菌につながる今週食べたものが開き、見本の記録で集めた菌は「まだいません」と出ない。
    /// 領域と内訳のどこにも菌の個数 (数字と「匹」) が出ない (issue #121)。もう一度押すと閉じる。
    @MainActor
    func testHealthEffectRowOpensBacteriaAndEatenFoods() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["developer_menu_open"].waitForExistence(timeout: uiTestWaitTimeout), "記録の画面に開発者メニューを開くボタンが無い")
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
        resetTuning(app: app)
        insertSampleRecordsInDeveloperMenu(app: app)
        closeDeveloperMenu(app: app)
        openTab(app: app, title: "つながり")
        let picker = app.segmentedControls["connection_page_picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: uiTestWaitTimeout), "つながりのタブに画面の切り替えが無い")
        tapUntilMatches(
            button: picker.buttons["健康への作用"],
            observed: navigationBar(app: app, title: "健康への作用"),
            condition: NSPredicate(format: "exists == true"),
            failureMessage: "切り替えを 3 回押してもタイトルが健康への作用に変わらない"
        )

        let row = app.buttons["health_effect_row_effect:kingram:digestion"]
        let bacteria = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "health_effect_bacterium_effect:kingram:digestion_"))
        XCTAssertTrue(row.waitForExistence(timeout: uiTestWaitTimeout))
        XCTAssertTrue(row.label.contains("菌が食物繊維を分解して"), "領域の紹介が読み上げの文に無い: \(row.label)")
        XCTAssertEqual(bacteria.count, 0, "押す前から内訳が開いている")
        row.tap()
        XCTAssertTrue(bacteria.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "押しても内訳が開かない")
        let labels = bacteria.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains { $0.contains("今週食べたもの: ") }, "今週食べたものが 1 つも出ていない: \(labels)")
        XCTAssertTrue(labels.contains { !$0.contains("まだいません") }, "見本の記録を入れても、どの菌も「まだいません」: \(labels)")
        for label in labels + [row.label] {
            XCTAssertNil(label.firstMatch(of: /[0-9０-９]/), "健康への作用に数字が出ている: \(label)")
        }
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "匹")).firstMatch.exists, "「匹」が出ている")
        attachScreenshot(app: app, name: "health-effect-2-opened")

        row.tap()
        XCTAssertTrue(bacteria.firstMatch.waitForNonExistence(timeout: uiTestWaitTimeout), "もう一度押しても内訳が閉じない")
    }
}
