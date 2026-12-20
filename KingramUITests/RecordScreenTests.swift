import XCTest

/// 記録の画面の UI テスト。4 種類の記録を入れて一覧に出ることと、アプリを起動し直しても残ること、行を消せること、日付を切り替えられることを確かめる。
final class RecordScreenTests: XCTestCase {
    /// 記録の画面の要素を待つ秒数。15 秒: CI の runner の Simulator では、画面の要素を探すだけで 9 秒かかった回があった (run 47396152972 の食材の絞り込み) ため、その倍に近い余裕を取る
    private let timeout: TimeInterval = 15

    override func setUp() {
        continueAfterFailure = false
    }

    /// `identifier` を持つ要素 (種類を問わない) を返す
    @MainActor
    private func element(app: XCUIApplication, identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// 量を入れる画面のナビゲーションバーの保存のボタン。`.any` で探すと iOS 26 のツールバーが識別子を付けた部品を包む要素に当たり、押せるかが変わらないため、ボタンとして探す
    @MainActor
    private func mealSaveButton(app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "record_meal_save").firstMatch
    }

    /// `button` の押せるかが `isEnabled` になるまで待ち、なったかを返す。入力の直後は画面の更新が XCUITest の待ちより遅れることがあるため待つ
    @MainActor
    private func waitForEnabled(button: XCUIElement, isEnabled: Bool) -> Bool {
        XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == %@", NSNumber(value: isEnabled)), object: button)], timeout: timeout) == .completed
    }

    /// `identifier` を持つ要素の数を返す
    @MainActor
    private func count(app: XCUIApplication, identifier: String) -> Int {
        app.descendants(matching: .any).matching(identifier: identifier).count
    }

    /// `identifier` の最初の行を左へなぞって「削除」を押し、行の数が減るまで待つ (消える動きの間は消した行がまだ見つかるため)
    @MainActor
    private func deleteFirstRow(app: XCUIApplication, identifier: String) {
        let rowCountBefore = count(app: app, identifier: identifier)
        // 行の中の要素ではなく、なぞって消す操作を持つ一覧の行 (cell) をなぞる
        let cell = app.cells.containing(.any, identifier: identifier).firstMatch
        let deleteButton = app.buttons["削除"]
        // 3 回: CI の runner でなぞる操作が一覧のスクロールと受け取られ、削除のボタンが出なかった回があった (run 47421211997) ため、ボタンが出るまでなぞり直す上限
        var swipeCount = 0
        for _ in 0..<3 where !deleteButton.exists {
            swipeCount += 1
            cell.swipeLeft()
            _ = deleteButton.waitForExistence(timeout: timeout / 3)
        }
        // なぞる行 (cell) には識別子が無いため、行の中の要素の識別子で残す
        recordRepeatedOperation(elementName: "\(identifier) の行 (左へなぞる)", operationCount: swipeCount)
        XCTAssertTrue(deleteButton.exists, "行を左へなぞっても削除のボタンが出ない")
        deleteButton.tap()
        let deadline = Date().addingTimeInterval(timeout)
        while count(app: app, identifier: identifier) >= rowCountBefore, Date() < deadline {
            // 0.2 秒: 行の数を見直す間隔。消える動き (0.3 秒前後) の間に数回見直せる短さ
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertLessThan(count(app: app, identifier: identifier), rowCountBefore, "\(identifier) を消しても行の数が減らない")
    }

    /// 選んでいる日の食べたもの・活動・うんちの行を全部消す (前の実行が端末に残した記録で、残っていることの確認が通ってしまわないようにするため)
    @MainActor
    private func deleteAllRows(app: XCUIApplication) {
        for identifier in ["record_meal_row", "record_walk_row", "record_stool_row"] {
            // 20 回: 前の実行が残しうる行の数 (1 回の実行で各 1 行) より十分多く、消せない時に止まらず失敗させる上限
            for _ in 0..<20 where count(app: app, identifier: identifier) > 0 {
                deleteFirstRow(app: app, identifier: identifier)
            }
            XCTAssertEqual(count(app: app, identifier: identifier), 0, "\(identifier) を消しきれない")
        }
    }

    /// 食材を名前で絞り込んで印を付け、絞り込んだまま「完了」で閉じる。閉じると量を入れずに記録されることを確かめる
    @MainActor
    private func selectFood(app: XCUIApplication, query: String, foodID: String) {
        let mealRowCountBefore = count(app: app, identifier: "record_meal_row")
        element(app: app, identifier: "record_add_meal").tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: timeout), "食材を選ぶ画面が出ない")
        searchField.tap()
        searchField.typeText(query)
        let food = element(app: app, identifier: "record_food_\(foodID)")
        XCTAssertTrue(food.waitForExistence(timeout: timeout), "絞り込んだ一覧に \(foodID) が無い")
        food.tap()
        app.buttons.matching(identifier: "record_food_picker_done").firstMatch.tap()
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: searchField)], timeout: timeout) == .completed,
            "「完了」を押しても食材を選ぶ画面が閉じない")
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", mealRowCountBefore + 1), object: app.descendants(matching: .any).matching(identifier: "record_meal_row"))],
                timeout: timeout) == .completed,
            "食材に印を付けて閉じても食べたものの行が 1 行だけ増えない: \(count(app: app, identifier: "record_meal_row")) 行")
    }

    /// 最初の食べたものの行を押して量を直す画面を開き、量の入力欄が出るまで待って返す
    @MainActor
    private func openMealAmountSheet(app: XCUIApplication) -> XCUIElement {
        element(app: app, identifier: "record_meal_row").tap()
        let gramsField = element(app: app, identifier: "record_meal_grams")
        XCTAssertTrue(gramsField.waitForExistence(timeout: timeout), "食べたものの行を押しても量を入れる画面が出ない")
        return gramsField
    }

    /// 食材を選んで記録し、その行を押して量を入れて保存する
    @MainActor
    private func addMeal(app: XCUIApplication, query: String, foodID: String, grams: String) {
        selectFood(app: app, query: query, foodID: foodID)
        let gramsField = openMealAmountSheet(app: app)
        gramsField.tap()
        gramsField.typeText(grams)
        XCTAssertTrue(waitForEnabled(button: mealSaveButton(app: app), isEnabled: true), "量が \(grams) のまま保存のボタンが押せない")
        mealSaveButton(app: app).tap()
    }

    /// 歩いた時間を入れて保存する
    @MainActor
    private func addWalk(app: XCUIApplication, minutes: String) {
        element(app: app, identifier: "record_add_walk").tap()
        let minutesField = element(app: app, identifier: "record_walk_minutes_input")
        XCTAssertTrue(minutesField.waitForExistence(timeout: timeout), "歩いた時間を入れる画面が出ない")
        minutesField.tap()
        minutesField.typeText(minutes)
        element(app: app, identifier: "record_walk_save").tap()
    }

    /// 実感の 3 つの段階を選ぶ (3 つとも選んだ時点で保存される)
    @MainActor
    private func chooseFeeling(app: XCUIApplication, levels: [(identifier: String, level: Int)]) {
        for (identifier, level) in levels {
            element(app: app, identifier: "record_feeling_\(identifier)_\(level)").tap()
        }
    }

    /// `target` が画面の一覧に読み込まれるまで上へなぞり、読み込まれたかを返す。
    /// 一覧 (List) は画面の外の行を読み込まないため、歩いた時間の区切りにヘルスケアの歩数の行が入って一覧が伸びた後は、
    /// 起動した直後の画面に下の区切り (実感) と開発者メニューの下の項目が無い (run 48956437137)
    @MainActor
    private func swipeUpUntilExists(app: XCUIApplication, target: XCUIElement) -> Bool {
        // 4 回: 記録の画面と開発者メニューの一覧は、どちらも画面 3 枚分より短いため
        for _ in 0..<4 where !target.exists {
            app.swipeUp()
        }
        return target.exists
    }

    /// 実感の各段階の行で、`levels` の段階が選ばれていて、その 1 つ上の段階は選ばれていないことを確かめる。
    /// 段階の丸が画面に無い時は見つかるまで画面を上へなぞるため、呼んだ後の一覧のスクロールの位置は呼ぶ前と変わることがある
    @MainActor
    private func assertFeeling(app: XCUIApplication, levels: [(identifier: String, level: Int)], file: StaticString = #filePath, line: UInt = #line) {
        for (identifier, level) in levels {
            let selected = element(app: app, identifier: "record_feeling_\(identifier)_\(level)")
            XCTAssertTrue(selected.waitForExistence(timeout: timeout) || swipeUpUntilExists(app: app, target: selected), "実感の \(identifier) の丸が無い", file: file, line: line)
            XCTAssertTrue(selected.isSelected, "実感の \(identifier) で \(level) が選ばれていない", file: file, line: line)
            if level < 5 {
                XCTAssertFalse(element(app: app, identifier: "record_feeling_\(identifier)_\(level + 1)").isSelected, "実感の \(identifier) で \(level + 1) が選ばれている", file: file, line: line)
            }
        }
    }

    /// 4 種類の記録を入れると今日の一覧に出て、アプリを起動し直しても残り、行を消すと一覧から消える。
    /// 起動し直しても残ることを確かめるため、端末に保存する入れ物で起動する。
    @MainActor
    func testRecordsAppearAndSurviveRelaunch() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(navigationBar(app: app, title: "記録").waitForExistence(timeout: timeout), "記録の画面が出ない")
        // 下で菌の札が既定の調整値で 7 つ出ることを確かめるため、前の UI テストや手で変えた調整値の上書きを消す
        resetTuning(app: app)
        closeDeveloperMenu(app: app)
        deleteAllRows(app: app)

        // ごぼう (100 g あたり食物繊維 5.7 g) を 100 g → 食物繊維 5.7 g
        addMeal(app: app, query: "ごぼう", foodID: "food:mext-8-2023:06084", grams: "100")
        XCTAssertTrue(element(app: app, identifier: "record_meal_row").waitForExistence(timeout: timeout), "食べたものの行が出ない")
        XCTAssertEqual(element(app: app, identifier: "record_meal_fiber").label, "5.7 g")
        // ごぼうは 7 つの菌につながる (同梱のデータの線: イヌリン → 4 つ、不溶性食物繊維 → 4 つ。乳酸菌は両方から届くが 1 つに数える)
        XCTAssertEqual(count(app: app, identifier: "record_meal_bacterium"), 7)

        addWalk(app: app, minutes: "30")
        XCTAssertTrue(element(app: app, identifier: "record_walk_row").waitForExistence(timeout: timeout), "歩いた記録の行が出ない")
        XCTAssertEqual(element(app: app, identifier: "record_walk_minutes").label, "30 分")

        element(app: app, identifier: "record_stool_form_banana").tap()
        XCTAssertTrue(element(app: app, identifier: "record_stool_row").waitForExistence(timeout: timeout), "うんちの行が出ない")
        XCTAssertEqual(element(app: app, identifier: "record_stool_form").label, "バナナ")

        // 前の実行が残した実感と違う値を選ぶ (起動し直した後に、この実行で保存した値だと見分けるため)
        let feelingLevels: [(identifier: String, level: Int)] =
            element(app: app, identifier: "record_feeling_belly_lightness_5").isSelected
            ? [("belly_lightness", 4), ("skin_condition", 2), ("mood", 3)] : [("belly_lightness", 5), ("skin_condition", 3), ("mood", 4)]
        // 3 つを選ぶ時は気分を 1 にして 1 回目の保存をし、その後に気分を押し直して同じ日の 1 件を書き換える (2 回目の保存を画面から通すため)
        chooseFeeling(app: app, levels: [feelingLevels[0], feelingLevels[1], ("mood", 1)])
        chooseFeeling(app: app, levels: [feelingLevels[2]])
        assertFeeling(app: app, levels: feelingLevels)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "record-filled"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.terminate()
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_meal_row").waitForExistence(timeout: timeout), "起動し直すと食べたものの行が消えている")
        XCTAssertEqual(element(app: app, identifier: "record_meal_fiber").label, "5.7 g")
        XCTAssertEqual(element(app: app, identifier: "record_walk_minutes").label, "30 分")
        XCTAssertEqual(element(app: app, identifier: "record_stool_form").label, "バナナ")
        // 行の数は、実感を探して一覧を上へなぞる前に数える (なぞった後は画面の外へ出た上の行が読み込まれず、0 行と数えられる。run 48967380631)
        for identifier in ["record_meal_row", "record_walk_row", "record_stool_row"] {
            XCTAssertEqual(count(app: app, identifier: identifier), 1, "起動し直した後の \(identifier) が 1 行でない")
        }
        assertFeeling(app: app, levels: feelingLevels)

        // 実感を探して上へなぞった後は上の行が読み込まれていないため、一覧の先頭まで戻してから消す。4 回の根拠は `swipeUpUntilExists` と同じ
        for _ in 0..<4 where !element(app: app, identifier: "record_meal_row").exists {
            app.swipeDown()
        }
        deleteAllRows(app: app)
    }

    /// 食材に印を付けて「完了」で閉じると、量を入れずに記録が 1 件増え、行には食材の名前だけが出て、食物繊維の量は出ず、関わる菌の札は出る。
    /// 行を押すと量を直す画面が開き、目安のある食材 (ごぼう) では目安が出る。0 g では保存のボタンが押せず空に戻すと押せて、量を入れて保存すると行に量と食物繊維の量が出る。
    /// 量を入れても保存せずに閉じると量は変わらず、量のある記録を開き直すと入力欄は保存した量で始まる。目安の無い食材 (バナナ) の量を直す画面には目安が出ない。画面のスクリーンショットを添付する。
    @MainActor
    func testSelectingFoodRecordsMealWithoutGramsAndGramsCanBeEditedLater() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: timeout), "記録の画面が出ない")
        // 下で菌の札が既定の調整値で 7 つ出ることを確かめるため、前の UI テストや手で変えた調整値の上書きを消す
        resetTuning(app: app)
        closeDeveloperMenu(app: app)

        selectFood(app: app, query: "ごぼう", foodID: "food:mext-8-2023:06084")
        // ごぼうは 7 つの菌につながる (同梱のデータの線: イヌリン → 4 つ、不溶性食物繊維 → 4 つ。乳酸菌は両方から届くが 1 つに数える)
        let row = element(app: app, identifier: "record_meal_row")
        XCTAssertTrue(row.staticTexts["ごぼう"].exists, "行に食材の名前だけの文字が無い")
        XCTAssertFalse(element(app: app, identifier: "record_meal_fiber").exists, "量の無い食べたものに食物繊維の量が出ている")
        XCTAssertEqual(count(app: app, identifier: "record_meal_bacterium"), 7)
        // 菌の札には菌の名前だけを出し、個数 (数字と「匹」) を出さない (issue #121)
        XCTAssertNil(
            element(app: app, identifier: "record_meal_bacterium").label.firstMatch(of: /[0-9０-９]|匹/), "菌の札に個数が出ている: \(element(app: app, identifier: "record_meal_bacterium").label)")
        attachScreenshot(app: app, name: "record-meal-without-grams")

        let gramsField = openMealAmountSheet(app: app)
        // ごぼうの目安: 出どころの表の 1 本 180 g から成分表の廃棄率 10 % を除いた 162 g
        let guide = element(app: app, identifier: "record_meal_amount_guide")
        XCTAssertTrue(guide.waitForExistence(timeout: timeout), "ごぼうの量を直す画面に目安が出ない")
        XCTAssertEqual(guide.label, "目安: 1 本で約 162 g (皮や根元など食べない部分を除いた重さ)")
        attachScreenshot(app: app, name: "record-meal-amount-guide")
        // 範囲の外の数 (0) では保存できず、消して空に戻すとまた保存できる (保存できる境界の両側)
        // 量を入れても、保存せずに閉じると記録の量は変わらない
        gramsField.tap()
        gramsField.typeText("50")
        app.buttons["閉じる"].tap()
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: gramsField)], timeout: timeout) == .completed,
            "閉じるを押しても量を入れる画面が閉じない")
        XCTAssertFalse(element(app: app, identifier: "record_meal_fiber").exists, "保存せずに閉じたのに食物繊維の量が出ている")
        XCTAssertTrue(row.staticTexts["ごぼう"].exists, "保存せずに閉じたのに行の文字が変わった")
        _ = openMealAmountSheet(app: app)
        XCTAssertTrue(waitForEnabled(button: mealSaveButton(app: app), isEnabled: true), "量が空のまま保存のボタンが押せない")
        gramsField.tap()
        gramsField.typeText("0")
        XCTAssertTrue(waitForEnabled(button: mealSaveButton(app: app), isEnabled: false), "量が 0 なのに保存のボタンが押せる")
        gramsField.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(waitForEnabled(button: mealSaveButton(app: app), isEnabled: true), "量を空に戻しても保存のボタンが押せない")
        gramsField.typeText("100")
        mealSaveButton(app: app).tap()
        // ごぼう (100 g あたり食物繊維 5.7 g) を 100 g → 食物繊維 5.7 g
        let fiber = element(app: app, identifier: "record_meal_fiber")
        XCTAssertTrue(fiber.waitForExistence(timeout: timeout), "量を入れて保存しても食物繊維の量が出ない")
        XCTAssertEqual(fiber.label, "5.7 g")
        XCTAssertTrue(row.staticTexts["ごぼう 100 g"].exists, "量を入れて保存しても行に量が出ない")
        XCTAssertEqual(count(app: app, identifier: "record_meal_row"), 1, "量を直すと食べたものの行が増えた")
        // 量のある記録を開き直すと、入力欄は保存した量で始まる
        XCTAssertEqual(openMealAmountSheet(app: app).value as? String, "100", "量のある記録の入力欄が保存した量で始まらない")
        app.buttons["閉じる"].tap()

        // 目安の無い食材は、量を直す画面に目安を出さない
        deleteFirstRow(app: app, identifier: "record_meal_row")
        selectFood(app: app, query: "バナナ", foodID: "food:mext-8-2023:07107")
        _ = openMealAmountSheet(app: app)
        XCTAssertFalse(element(app: app, identifier: "record_meal_amount_guide").exists, "目安の無いバナナの量を直す画面に目安が出ている")
    }

    /// 食材を選んで記録した後の先読みは 1 回だけで、後から量を入れても先読みしない (issue #90)。
    /// 何回目の受け取りかを本文に書く `GutPostSource` (起動引数 `-uiTestGutPostSource`) で、腸内SNS を開いた時の受け取りが 2 回目 (1 回目は先読み) になることを確かめる。
    /// 量を入れた時にも先読みする実装では 3 回目になって落ちる
    @MainActor
    func testEditingGramsDoesNotPrefetchAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestGutPostSource"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: timeout), "記録の画面が出ない")
        selectFood(app: app, query: "ごぼう", foodID: "food:mext-8-2023:06084")
        // 4 秒: 先読みの待ち (2 秒) の後に、先読みの受け取りが終わるまでの余裕
        sleep(4)
        let gramsField = openMealAmountSheet(app: app)
        gramsField.tap()
        gramsField.typeText("100")
        mealSaveButton(app: app).tap()
        XCTAssertTrue(element(app: app, identifier: "record_meal_fiber").waitForExistence(timeout: timeout), "量を入れて保存しても食物繊維の量が出ない")
        // 4 秒: 上と同じ。量を入れた時にも先読みする実装なら受け取りが終わっている長さ
        sleep(4)
        openTab(app: app, title: "腸内SNS")
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        XCTAssertTrue(
            posts.matching(NSPredicate(format: "label CONTAINS %@", "受け取り 2 回目")).firstMatch.waitForExistence(timeout: timeout), "開いた時の受け取りが 2 回目でない")
        // 開いた直後は前の受け取りの投稿が出ていることがあるため、入れ替わるなら入れ替わり終わるまで待ってから見直す
        waitForUnexpectedUpdate()
        XCTAssertTrue(
            posts.matching(NSPredicate(format: "label CONTAINS %@", "受け取り 2 回目")).firstMatch.exists, "量を入れた時にも先読みした (開いた時の受け取りが 3 回目になった)")
    }

    /// 歩いた時間の区切りに、ヘルスケアの歩数の行が出る。起動した直後 (歩数の読み取りを頼む前) は連携をすすめるボタンが出て、
    /// 開発者メニューで見本の歩数 8,000 歩を出すと、行に「8,000 歩」と出る。アプリが前面に戻るとヘルスケアから読み直し、
    /// まだ頼んでいない simulator では連携をすすめるボタンに戻る。画面のスクリーンショットを添付する。
    /// 許可した後の読み直しは `testConnectingHealthReadsStepsAfterAllowing`、ヘルスケアにある歩数の読み取りは `testStepsInHealthAreReadForSelectedDay` が確かめる
    @MainActor
    func testHealthStepsRowRecommendsConnectingAndShowsSteps() {
        let app = XCUIApplication()
        // ほかのテストで許可したヘルスケアの読み取りを、頼む前に戻す
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_walk").waitForExistence(timeout: timeout), "記録の画面が出ない")
        XCTAssertTrue(element(app: app, identifier: "record_health_steps_row").waitForExistence(timeout: timeout), "歩いた時間の区切りに歩数の行が無い")
        XCTAssertTrue(element(app: app, identifier: "record_health_connect").exists, "読み取りを頼む前に、ヘルスケアとつなぐボタンが無い")
        XCTAssertFalse(element(app: app, identifier: "record_health_steps").exists, "読み取りを頼む前に歩数が出ている")
        attachScreenshot(app: app, name: "record-health-connect")

        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        let showSteps = app.buttons["developer_menu_show_sample_health_steps"]
        XCTAssertTrue(app.buttons["developer_menu_close"].waitForExistence(timeout: timeout), "開発者メニューが開かない")
        XCTAssertTrue(swipeUpUntilExists(app: app, target: showSteps), "開発者メニューに見本の歩数を出すボタンが無い")
        showSteps.tap()
        closeDeveloperMenu(app: app)
        let steps = element(app: app, identifier: "record_health_steps")
        XCTAssertTrue(steps.waitForExistence(timeout: timeout), "見本の歩数を出しても歩数が出ない")
        XCTAssertEqual(steps.label, "8,000 歩")
        XCTAssertFalse(element(app: app, identifier: "record_health_connect").exists, "歩数を出した後も、ヘルスケアとつなぐボタンが残っている")
        attachScreenshot(app: app, name: "record-health-steps")

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(
            element(app: app, identifier: "record_health_connect").waitForExistence(timeout: timeout),
            "前面に戻っても歩数を読み直さず、見本の歩数が残っている")
        XCTAssertFalse(steps.exists, "前面に戻って読み直した後も、見本の歩数が出ている")
    }

    /// 「ヘルスケアとつなぐ」を押すと OS のヘルスケアの許可の画面が出て、許可すると連携をすすめるボタンが消え、その日の歩数を読み直す。
    /// CI の simulator のヘルスケアには歩数が無いため、歩数が無い日の文が出る。画面のスクリーンショットを添付する
    @MainActor
    func testConnectingHealthReadsStepsAfterAllowing() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let connect = element(app: app, identifier: "record_health_connect")
        XCTAssertTrue(connect.waitForExistence(timeout: timeout), "読み取りを頼む前に、ヘルスケアとつなぐボタンが無い")
        connect.tap()
        allowHealthAccess(app: app)
        let steps = element(app: app, identifier: "record_health_steps")
        XCTAssertTrue(steps.waitForExistence(timeout: timeout), "許可した後に歩数の行の文が出ない")
        XCTAssertEqual(steps.label, "ヘルスケアにこの日の歩数がありません")
        XCTAssertFalse(connect.exists, "許可した後も、ヘルスケアとつなぐボタンが残っている")
        attachScreenshot(app: app, name: "record-health-allowed-no-steps")
        // 後のテストに許可を持ち越さない
        app.resetAuthorizationStatus(for: .health)
    }

    /// 「ヘルスケアとつなぐ」を押して OS の許可の画面で許可しなかった時も、連携をすすめるボタンが消え、歩数が無い日の文が出る。
    /// アプリは許可されたかを知れず、許可されていない時は歩数が無いように見えるため (`HealthStepsState` のコメントの Apple の文書)
    @MainActor
    func testDenyingHealthShowsNoStepsText() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let connect = element(app: app, identifier: "record_health_connect")
        XCTAssertTrue(connect.waitForExistence(timeout: timeout), "読み取りを頼む前に、ヘルスケアとつなぐボタンが無い")
        connect.tap()
        let dontAllow = app.buttons.matching(NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "許可しない"])).firstMatch
        XCTAssertTrue(dontAllow.waitForExistence(timeout: timeout), "ヘルスケアの許可の画面に許可しないボタンが無い")
        dontAllow.tap()
        // 許可しないと、OS が「後でヘルスケアの app でオンにできる」の確認を出す (CI の録画で確かめた)
        let ok = app.buttons.matching(NSPredicate(format: "label == %@", "OK")).firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: timeout), "許可しなかった後の OS の確認が出ない")
        ok.tap()
        XCTAssertTrue(
            healthStepsText(app: app, label: "ヘルスケアにこの日の歩数がありません").waitForExistence(timeout: timeout),
            "許可しなかった後に、歩数が無い日の文が出ない")
        XCTAssertFalse(connect.exists, "許可しなかった後も、ヘルスケアとつなぐボタンが残っている")
        attachScreenshot(app: app, name: "record-health-denied")
        // 後のテストに許可の状態を持ち越さない
        app.resetAuthorizationStatus(for: .health)
    }

    /// ヘルスケアに歩数がある日を選ぶと、その日の歩数の合計を読んで「8,000 歩」と出し、歩数が無い日 (今日) に切り替えると歩数が無い日の文に変わる。
    /// 開発者メニューからヘルスケアの前の日に見本の歩数 8,000 歩を書き (OS の許可の画面で書き込みと読み取りを許可する)、記録の画面で前の日と今日を切り替えて確かめる。
    /// 画面のスクリーンショットを添付する
    @MainActor
    func testStepsInHealthAreReadForSelectedDay() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_walk").waitForExistence(timeout: timeout), "記録の画面が出ない")
        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        XCTAssertTrue(app.buttons["developer_menu_close"].waitForExistence(timeout: timeout), "開発者メニューが開かない")
        let writeSteps = app.buttons["developer_menu_write_sample_health_steps"]
        XCTAssertTrue(swipeUpUntilExists(app: app, target: writeSteps), "開発者メニューにヘルスケアへ見本の歩数を書くボタンが無い")
        writeSteps.tap()
        allowHealthAccess(app: app)
        XCTAssertTrue(
            element(app: app, identifier: "developer_menu_sample_health_steps_written").waitForExistence(timeout: timeout),
            "ヘルスケアの前の日に見本の歩数を書けない")
        closeDeveloperMenu(app: app)

        element(app: app, identifier: "record_previous_day").tap()
        XCTAssertTrue(healthStepsText(app: app, label: "8,000 歩").waitForExistence(timeout: timeout), "ヘルスケアに歩数がある前の日を選んでも、その日の歩数が出ない")
        attachScreenshot(app: app, name: "record-health-steps-from-health")
        element(app: app, identifier: "record_next_day").tap()
        XCTAssertTrue(
            healthStepsText(app: app, label: "ヘルスケアにこの日の歩数がありません").waitForExistence(timeout: timeout),
            "歩数が無い今日に切り替えても、前の日の歩数が残っている")
        // 後のテストに許可を持ち越さない
        app.resetAuthorizationStatus(for: .health)
    }

    /// 歩数の行の文のうち、文字が `label` のもの。日を切り替えた直後に前の日の行の文を拾わないよう、文字で絞る
    @MainActor
    private func healthStepsText(app: XCUIApplication, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "record_health_steps").matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// OS のヘルスケアの許可の画面で、すべての項目をオンにし、記録済みのすべてのデータを渡す方を選んで許可する。
    /// 許可の画面は 2 枚ある。1 枚目で渡す項目を、2 枚目で渡す期間 (過去 30 日と今後か、記録済みのすべてと今後) を選ぶ (Xcode 27.1 の simulator の CI の run 49105861334 の録画で確かめた)。
    /// 部品は、OS が付けた identifier があるものは identifier で、期間の行は並びの位置で探す。文言は OS の版で変わるため
    @MainActor
    private func allowHealthAccess(app: XCUIApplication) {
        let selectAll = element(app: app, identifier: "UIA.Health.AuthSheet.AllCategoryButton")
        XCTAssertTrue(selectAll.waitForExistence(timeout: timeout), "ヘルスケアの許可の画面が出ない")
        attachScreenshot(app: app, name: "record-health-permission-sheet")
        selectAll.tap()
        let next = app.buttons["UIA.Health.Allow.Button"]
        XCTAssertTrue(swipeUpUntilExists(app: app, target: next), "ヘルスケアの許可の画面に、期間を選ぶ画面へ進むボタンが無い")
        XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: timeout), "すべての項目をオンにしても、期間を選ぶ画面へ進むボタンを押せない")
        next.tap()

        XCTAssertTrue(app.navigationBars["HealthUI.HKAuthorizationTimeBoundedView"].waitForExistence(timeout: timeout), "渡す期間を選ぶ画面が出ない")
        XCTAssertTrue(selectAll.waitForNonExistence(timeout: timeout), "渡す期間を選ぶ画面に進んでも、項目を選ぶ画面が残っている")
        let allRecordedData = app.tables.cells.element(boundBy: 1)
        XCTAssertTrue(allRecordedData.waitForExistence(timeout: timeout), "渡す期間を選ぶ画面に、記録済みのすべてのデータを渡す行が無い")
        allRecordedData.tap()
        attachScreenshot(app: app, name: "record-health-permission-period")
        // 2 枚目の許可のボタンには identifier が無い
        let allow = app.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "許可"])).firstMatch
        XCTAssertTrue(allow.wait(for: \.isEnabled, toEqual: true, timeout: timeout), "渡す期間を選んでも、許可のボタンを押せない")
        allow.tap()
    }

    /// 記録の画面に「活動」の文字が無く、歩いた記録の区切りは「歩いた時間」と出る。種類の名前を入れて足すと、その名前の区切りが並び、した時間を入れると行に出る。
    /// 足してある種類と同じ名前と、歩いた記録の区切りと同じ名前では保存できない。足した種類を消すと、区切りとその種類の記録が消える。画面のスクリーンショットを添付する。
    @MainActor
    func testUserAddsActivityKindAndRecordsItsMinutes() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_walk").waitForExistence(timeout: timeout), "記録の画面が出ない")
        XCTAssertFalse(app.staticTexts["活動"].exists, "記録の画面に「活動」の文字がある")
        XCTAssertTrue(app.staticTexts["歩いた時間"].exists, "歩いた記録の区切りに「歩いた時間」が無い")

        addCustomActivityKind(app: app, name: "水泳")
        let addMinutes = element(app: app, identifier: "record_add_custom_activity")
        XCTAssertTrue(addMinutes.waitForExistence(timeout: timeout), "種類を足しても、その種類の区切りが出ない")
        XCTAssertEqual(addMinutes.label, "水泳の時間を足す")
        addMinutes.tap()
        let minutesField = element(app: app, identifier: "record_custom_activity_minutes_input")
        XCTAssertTrue(minutesField.waitForExistence(timeout: timeout), "水泳の時間を入れる画面が出ない")
        minutesField.tap()
        minutesField.typeText("45")
        app.buttons.matching(identifier: "record_custom_activity_save").firstMatch.tap()
        XCTAssertTrue(element(app: app, identifier: "record_custom_activity_row").waitForExistence(timeout: timeout), "水泳の記録の行が出ない")
        XCTAssertEqual(element(app: app, identifier: "record_custom_activity_minutes").label, "45 分")
        attachScreenshot(app: app, name: "record-custom-activity")

        // 足してある種類と同じ名前・歩いた記録の区切りと同じ名前では保存できず、違う名前なら保存できる (保存できる境界の両側)
        element(app: app, identifier: "record_add_custom_activity_kind").tap()
        let nameField = element(app: app, identifier: "record_custom_activity_kind_name_input")
        XCTAssertTrue(nameField.waitForExistence(timeout: timeout), "種類を足す画面が出ない")
        let saveButton = app.buttons.matching(identifier: "record_custom_activity_kind_save").firstMatch
        nameField.tap()
        nameField.typeText("水泳")
        XCTAssertTrue(waitForEnabled(button: saveButton, isEnabled: false), "足してある種類と同じ名前で保存のボタンが押せる")
        nameField.typeText("2")
        XCTAssertTrue(waitForEnabled(button: saveButton, isEnabled: true), "足してある種類と違う名前で保存のボタンが押せない")
        // 「水泳2」の 3 文字を消してから入れ直す
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "歩いた時間")
        XCTAssertTrue(waitForEnabled(button: saveButton, isEnabled: false), "歩いた記録の区切りと同じ名前で保存のボタンが押せる")
        attachScreenshot(app: app, name: "record-custom-activity-kind-sheet")

        // 足した種類を消すと、区切りとその種類の記録が消える
        XCTAssertTrue(element(app: app, identifier: "record_custom_activity_kind_row").waitForExistence(timeout: timeout), "種類を足す画面に足した種類が並ばない")
        deleteFirstRow(app: app, identifier: "record_custom_activity_kind_row")
        XCTAssertEqual(count(app: app, identifier: "record_custom_activity_kind_row"), 0, "種類を消しても、種類を足す画面の一覧に残っている")
        app.buttons["閉じる"].tap()
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: element(app: app, identifier: "record_custom_activity_row"))],
                timeout: timeout) == .completed,
            "種類を消しても、その種類の記録の行が残っている")
        XCTAssertFalse(element(app: app, identifier: "record_add_custom_activity").exists, "種類を消しても、その種類の区切りが残っている")
    }

    /// 足した種類の区切りは足した順に並ぶ。足した種類の記録の行を 1 件左へなぞって消すと、その行だけが消え、種類の区切りとほかの種類の記録は残る。
    @MainActor
    func testCustomActivityKindsAreOrderedAndOneRecordCanBeDeleted() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_custom_activity_kind").waitForExistence(timeout: timeout), "記録の画面が出ない")
        addCustomActivityKind(app: app, name: "水泳")
        addCustomActivityKind(app: app, name: "ヨガ")
        let addMinutesButtons = app.descendants(matching: .any).matching(identifier: "record_add_custom_activity")
        XCTAssertEqual(addMinutesButtons.count, 2, "足した 2 つの種類の区切りが並ばない")
        XCTAssertEqual(addMinutesButtons.element(boundBy: 0).label, "水泳の時間を足す", "先に足した種類が上に並ばない")
        XCTAssertEqual(addMinutesButtons.element(boundBy: 1).label, "ヨガの時間を足す", "後に足した種類が下に並ばない")
        XCTAssertLessThan(addMinutesButtons.element(boundBy: 0).frame.minY, addMinutesButtons.element(boundBy: 1).frame.minY, "先に足した種類の区切りが画面の上にない")

        addCustomActivityMinutes(app: app, kindIndex: 0, minutes: "30")
        addCustomActivityMinutes(app: app, kindIndex: 1, minutes: "20")
        XCTAssertEqual(count(app: app, identifier: "record_custom_activity_row"), 2, "2 つの種類の記録の行が並ばない")

        // 上の行 (水泳の 30 分) を消す
        deleteFirstRow(app: app, identifier: "record_custom_activity_row")
        XCTAssertEqual(count(app: app, identifier: "record_custom_activity_row"), 1)
        XCTAssertEqual(element(app: app, identifier: "record_custom_activity_minutes").label, "20 分", "消していないヨガの記録が残らない")
        XCTAssertEqual(addMinutesButtons.count, 2, "記録の行を消すと、種類の区切りまで消える")
    }

    /// `kindIndex` 番目 (上から、0 始まり) の種類の区切りの「＋」から時間を入れて保存し、入力の画面が閉じるまで待つ
    @MainActor
    private func addCustomActivityMinutes(app: XCUIApplication, kindIndex: Int, minutes: String) {
        app.descendants(matching: .any).matching(identifier: "record_add_custom_activity").element(boundBy: kindIndex).tap()
        let minutesField = element(app: app, identifier: "record_custom_activity_minutes_input")
        XCTAssertTrue(minutesField.waitForExistence(timeout: timeout), "時間を入れる画面が出ない")
        minutesField.tap()
        minutesField.typeText(minutes)
        app.buttons.matching(identifier: "record_custom_activity_save").firstMatch.tap()
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: minutesField)], timeout: timeout) == .completed,
            "時間を保存しても、入力の画面が閉じない")
    }

    /// 記録する種類を足す画面を開き、名前を入れて保存し、画面が閉じるまで待つ
    @MainActor
    private func addCustomActivityKind(app: XCUIApplication, name: String) {
        element(app: app, identifier: "record_add_custom_activity_kind").tap()
        let nameField = element(app: app, identifier: "record_custom_activity_kind_name_input")
        XCTAssertTrue(nameField.waitForExistence(timeout: timeout), "種類を足す画面が出ない")
        nameField.tap()
        nameField.typeText(name)
        app.buttons.matching(identifier: "record_custom_activity_kind_save").firstMatch.tap()
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: nameField)], timeout: timeout) == .completed,
            "種類を保存しても、種類を足す画面が閉じない")
    }

    /// 食材を選ぶ画面で、名前で絞り込むと当たる食材だけが残る。画面のスクリーンショットを添付する。
    @MainActor
    func testFoodPickerFiltersByName() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        element(app: app, identifier: "record_add_meal").tap()
        XCTAssertTrue(element(app: app, identifier: "record_food_food:mext-8-2023:06084").waitForExistence(timeout: timeout), "食材の一覧にごぼうが無い")
        let picker = XCTAttachment(screenshot: app.screenshot())
        picker.name = "record-food-picker"
        picker.lifetime = .keepAlways
        add(picker)

        let searchField = app.searchFields.firstMatch
        searchField.tap()
        // ひらがなで入れてカタカナの名前に当たることを確かめる。一覧の下の方 (絞り込む前は画面の外) の食材を選ぶ
        searchField.typeText("よーぐると")
        XCTAssertTrue(element(app: app, identifier: "record_food_food:mext-8-2023:13025").waitForExistence(timeout: timeout), "「よーぐると」でヨーグルトが出ない")
        XCTAssertFalse(element(app: app, identifier: "record_food_food:mext-8-2023:06084").exists, "「よーぐると」でごぼうが残っている")
    }

    /// 食材を選ぶ画面に出さない食材 (成分表から足した りんご ジャム) は、ひらがなと空白で区切った 2 語で検索しても出ない (issue #169)。
    /// 画面に出す成分表から足した食材 (パプリカ) を、ひらがなで検索して選ぶと、記録の画面に出る。つながりの画面の食材の段には、食べたその食材が並び、
    /// 食べていない成分表から足した食材 (めキャベツ) は並ばない (issue #122)。画面のスクリーンショットを添付する。
    @MainActor
    func testGeneratedFoodCanBeSearchedRecordedAndShownInConnection() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        element(app: app, identifier: "record_add_meal").tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: timeout), "食材を選ぶ画面が出ない")
        searchField.tap()
        searchField.typeText("りんご じゃむ")
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'record_food_food:'")))],
                timeout: timeout) == .completed,
            "食材を選ぶ画面に出さない りんご ジャム が「りんご じゃむ」で出る")
        attachScreenshot(app: app, name: "record-food-picker-hidden-food")
        searchField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "りんご じゃむ".count) + "ぱぷりか")
        let generatedPaprika = element(app: app, identifier: "record_food_food:mext-8-2023:06247")
        XCTAssertTrue(generatedPaprika.waitForExistence(timeout: timeout), "「ぱぷりか」で成分表から足したパプリカが出ない")
        XCTAssertFalse(element(app: app, identifier: "record_food_food:mext-8-2023:06245").exists, "「パプリカ」を含まない 1 品ずつ選んだピーマンが残っている")
        attachScreenshot(app: app, name: "record-food-picker-generated-food")
        generatedPaprika.tap()
        app.buttons.matching(identifier: "record_food_picker_done").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["パプリカ"].waitForExistence(timeout: timeout), "選んだ成分表の食材が記録の画面に出ない")
        attachScreenshot(app: app, name: "record-generated-food")

        openTab(app: app, title: "つながり")
        XCTAssertTrue(app.buttons["connection_food_food:mext-8-2023:06247"].waitForExistence(timeout: timeout), "食べた成分表の食材がつながりの画面の食材の段に無い")
        XCTAssertTrue(app.buttons["connection_food_food:mext-8-2023:06084"].exists, "1 品ずつ選んだ食材 (ごぼう) が食材の段に無い")
        XCTAssertFalse(app.buttons["connection_food_food:mext-8-2023:06283"].exists, "食べていない成分表の食材が食材の段に並んでいる")
        attachScreenshot(app: app, name: "connection-with-generated-food")
    }

    /// 菌が減る方向の食材 (ベーコン) を食材を選ぶ画面で選んで記録できる。つながりの画面でベーコンを押すと、減る方向の線の先の菌 (ユーバクテリウム) が「減る方向」になり、
    /// 研究の報告として紹介するカードが出る。似ているが減る方向の線を持たない食材 (ごぼう) を押すと、その菌は「減る方向」でなくなり、カードも消える (issue #123)。画面のスクリーンショットを添付する。
    @MainActor
    func testDecreaseFoodCanBeRecordedAndShowsDecreasePathInConnection() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        element(app: app, identifier: "record_add_meal").tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: timeout), "食材を選ぶ画面が出ない")
        searchField.tap()
        searchField.typeText("べーこん")
        let bacon = element(app: app, identifier: "record_food_food:mext-8-2023:11183")
        XCTAssertTrue(bacon.waitForExistence(timeout: timeout), "「べーこん」でベーコンが出ない")
        attachScreenshot(app: app, name: "record-food-picker-bacon")
        bacon.tap()
        app.buttons.matching(identifier: "record_food_picker_done").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["ベーコン"].waitForExistence(timeout: timeout), "選んだベーコンが記録の画面に出ない")

        openTab(app: app, title: "つながり")
        let baconInTier = app.buttons["connection_food_food:mext-8-2023:11183"]
        XCTAssertTrue(baconInTier.waitForExistence(timeout: timeout), "ベーコンがつながりの画面の食材の段に無い")
        baconInTier.tap()
        let eubacterium = app.staticTexts["connection_node_bacterium:genus:eubacterium"]
        XCTAssertEqual(eubacterium.value as? String, "減る方向")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:genus:ruminococcus"].value as? String, "減る方向")
        XCTAssertEqual(app.staticTexts["connection_node_bacterium:genus:bifidobacterium"].value as? String, "薄い")
        let decreaseCard = app.descendants(matching: .any)["connection_decrease_card"]
        XCTAssertTrue(decreaseCard.waitForExistence(timeout: timeout), "菌が減る方向のカードが出ない")
        XCTAssertTrue(decreaseCard.label.contains("ユーバクテリウム") && decreaseCard.label.contains("報告されています"), "カードに減る方向の菌と報告の文が出ない: \(decreaseCard.label)")
        attachScreenshot(app: app, name: "connection-bacon-decrease")
        // カードは 5 段の道筋の下にあり最初の画面に収まらないため、見える位置まで送ってから撮る。
        // 5 回: 道筋の 5 段は画面 2 つ分ほどの高さで、1 回の swipeUp で送れる量より十分多い回数にした
        for _ in 0..<5 where !decreaseCard.isHittable {
            app.swipeUp()
        }
        attachScreenshot(app: app, name: "connection-bacon-decrease-card")

        // 食材の段は画面の上にあるため、押す前に戻す。5 回は上と同じ理由
        for _ in 0..<5 where !app.buttons["connection_food_food:mext-8-2023:06084"].isHittable {
            app.swipeDown()
        }
        app.buttons["connection_food_food:mext-8-2023:06084"].tap()
        XCTAssertNotEqual(eubacterium.value as? String, "減る方向", "ごぼうを選んでもユーバクテリウムが減る方向のまま")
        XCTAssertFalse(decreaseCard.exists, "ごぼうを選んでも菌が減る方向のカードが残っている")
    }

    /// 食材を選ぶ画面に出す成分表から作った食材のうち名前の最も長いもの (高カカオチョコレート: 10 文字) を食べても、つながりの画面の食材の段の要素が画面の幅からはみ出さない。画面のスクリーンショットを添付する。
    @MainActor
    func testLongGeneratedFoodNameFitsInConnectionTier() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        element(app: app, identifier: "record_add_meal").tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: timeout), "食材を選ぶ画面が出ない")
        searchField.tap()
        searchField.typeText("かかお ちょこ")
        let longNameFood = element(app: app, identifier: "record_food_food:mext-8-2023:15187")
        XCTAssertTrue(longNameFood.waitForExistence(timeout: timeout), "名前の長い成分表の食材が検索で出ない")
        longNameFood.tap()
        app.buttons.matching(identifier: "record_food_picker_done").firstMatch.tap()

        openTab(app: app, title: "つながり")
        let tierFood = app.buttons["connection_food_food:mext-8-2023:15187"]
        XCTAssertTrue(tierFood.waitForExistence(timeout: timeout), "食べた名前の長い食材が食材の段に無い")
        let windowFrame = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(tierFood.frame.minX, windowFrame.minX, "食材の段の要素が画面の左にはみ出している: \(tierFood.frame)")
        XCTAssertLessThanOrEqual(tierFood.frame.maxX, windowFrame.maxX, "食材の段の要素が画面の右にはみ出している: \(tierFood.frame)")
        attachScreenshot(app: app, name: "connection-with-long-generated-food-name")
    }

    /// 食材を選ぶ画面は押しても閉じず、押した食材に印が付き、もう一度押すと外れる。下へなぞって閉じると、印の残っている食材だけが量なしで記録される。画面のスクリーンショットを添付する。
    @MainActor
    func testFoodPickerRecordsAllMarkedFoodsWhenSwipedDown() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        element(app: app, identifier: "record_add_meal").tap()
        let foods = ["06084", "06153", "06223"].map { app.buttons["record_food_food:mext-8-2023:\($0)"] }
        XCTAssertTrue(foods[0].waitForExistence(timeout: timeout), "食材の一覧にごぼうが無い")
        for food in foods {
            XCTAssertFalse(food.isSelected, "開いた時に印が付いている")
            food.tap()
            XCTAssertTrue(food.isSelected, "押しても印が付かない")
        }
        foods[1].tap()
        XCTAssertFalse(foods[1].isSelected, "もう一度押しても印が外れない")
        attachScreenshot(app: app, name: "record-food-picker-marked")

        // ナビゲーションバーの題名から画面の下までなぞり、sheet を下へ閉じる。
        // 0.1 秒: 長押しと判定されずになぞり始める短さで、GutSNSTests の引っ張る操作と同じ値。0.95: 画面の下端のシステムの操作の領域に触れない範囲で、最も長くなぞる位置
        app.staticTexts["食材を選ぶ"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        let rows = app.descendants(matching: .any).matching(identifier: "record_meal_row")
        XCTAssertTrue(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: rows)], timeout: timeout) == .completed,
            "閉じても印を付けた 2 品が記録されない: \(rows.count) 行")
        XCTAssertFalse(foods[0].exists, "下へなぞっても食材を選ぶ画面が閉じない")
        // 量を入れない記録は、食材の名前だけの文字になる
        XCTAssertTrue(app.staticTexts["ごぼう"].exists, "印を付けたごぼうが量なしで出ない")
        XCTAssertTrue(app.staticTexts["にんにく"].exists, "印を付けたにんにくが量なしで出ない")
        XCTAssertFalse(app.staticTexts["たまねぎ"].exists, "印を外したたまねぎが記録されている")
        attachScreenshot(app: app, name: "record-meals-marked")
    }

    /// 今日より先には進めず、前の日に入れた記録は前の日にだけ出る。
    @MainActor
    func testSwitchingDaysShowsEachDaysRecords() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let dateLabel = element(app: app, identifier: "record_date")
        XCTAssertTrue(dateLabel.waitForExistence(timeout: timeout), "日付が出ない")
        let today = dateLabel.label
        XCTAssertFalse(element(app: app, identifier: "record_next_day").isEnabled, "今日なのに次の日へ進める")

        element(app: app, identifier: "record_previous_day").tap()
        XCTAssertNotEqual(dateLabel.label, today, "前の日に切り替わらない")
        XCTAssertTrue(element(app: app, identifier: "record_next_day").isEnabled, "前の日から次の日へ戻れない")
        addWalk(app: app, minutes: "15")
        XCTAssertTrue(element(app: app, identifier: "record_walk_row").waitForExistence(timeout: timeout), "前の日の歩いた記録の行が出ない")
        XCTAssertEqual(element(app: app, identifier: "record_walk_minutes").label, "15 分")

        element(app: app, identifier: "record_next_day").tap()
        XCTAssertEqual(dateLabel.label, today, "今日に戻らない")
        XCTAssertFalse(element(app: app, identifier: "record_walk_row").exists, "前の日の記録が今日に出ている")

        element(app: app, identifier: "record_previous_day").tap()
        XCTAssertTrue(element(app: app, identifier: "record_walk_row").waitForExistence(timeout: timeout), "前の日に戻ると歩いた記録の行が無い")
    }

    /// `element` の label が `label` と等しい (`isEqual` が false なら等しくない) 状態になるまで待ち、なったかを返す。画面の更新が XCUITest の読み取りより遅れることがあるため待つ
    @MainActor
    private func waitForLabel(element: XCUIElement, label: String, isEqual: Bool) -> Bool {
        XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: isEqual ? "label == %@" : "label != %@", label), object: element)], timeout: timeout) == .completed
    }

    /// 起きてはいけない画面の変化 (日付の選び直し) が起きるなら起き終わるまで待つ。起きないことを確かめるため、条件でなく時間で待つ
    @MainActor
    private func waitForUnexpectedUpdate() {
        // 2 秒: 前に戻った時の画面の更新より十分長い。選び直しを外した確認の実行 (CI) では、この待ちの間に今日へ変わって落ちた
        RunLoop.current.run(until: Date().addingTimeInterval(2))
    }

    /// `name` の名前で今の画面のスクリーンショットを結果に残す (CI の artifact `screenshots` で見るため)
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// うんちの形を選んで記録すると、💩 と形ごとの絵文字 (コロコロ 🪨・かたい 💎・バナナ 🍌・やわらかい 🫧・水っぽい 💦) の雨が降る (issue #154)。
    /// 雨は数秒で降り終わるため、降らせ始めた回数と絵文字の種類を DEBUG ビルドの印 (`stool_rain_last`) で確かめ、1 回目の雨の画面を添付する。
    @MainActor
    func testRecordingStoolRainsFormEmojis() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        XCTAssertTrue(navigationBar(app: app, title: "記録").waitForExistence(timeout: timeout), "記録の画面が出ない")
        // 降らせる数の上書きを持ち越さない (0 にした上書きが残ると雨が降らない)
        resetTuning(app: app)
        closeDeveloperMenu(app: app)
        let lastRain = element(app: app, identifier: "stool_rain_last")
        for (index, form) in [("pellets", "🪨"), ("hard", "💎"), ("banana", "🍌"), ("soft", "🫧"), ("watery", "💦")].enumerated() {
            let formButton = element(app: app, identifier: "record_stool_form_\(form.0)")
            XCTAssertTrue(swipeUpUntilExists(app: app, target: formButton), "うんちの形のボタン \(form.0) が無い")
            formButton.tap()
            // 降っている間の画面を添付する。雨は数秒で降り終わり、CI の runner では要素を探すだけで十数秒止まる回があるため、出たかで合否を決めない (合否は下の印で決める)
            if element(app: app, identifier: "stool_rain").waitForExistence(timeout: 3) {
                attachScreenshot(app: app, name: "stool-rain-\(form.0)")
            }
            XCTAssertTrue(
                waitForValue(element: lastRain, value: "\(index + 1) 💩\(form.1)"),
                "\(form.0) を記録した雨の絵文字が違う: \(lastRain.value as? String ?? "")")
        }
    }

    /// `element` の値が `value` になるまで待ち、なったかを返す
    @MainActor
    private func waitForValue(element: XCUIElement, value: String) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)], timeout: timeout) == .completed
    }

    /// 実感を選んで保存した後に、開発者メニューで記録を全部消すと、実感の丸の選択も消える (保存データと画面の選択がずれない)。
    @MainActor
    func testFeelingFormFollowsDeletedRecords() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let levels: [(identifier: String, level: Int)] = [("belly_lightness", 4), ("skin_condition", 2), ("mood", 3)]
        chooseFeeling(app: app, levels: levels)
        assertFeeling(app: app, levels: levels)

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "記録",
            identifier: "developer_menu_delete_all_records",
            observed: element(app: app, identifier: "record_feeling_\(levels[0].identifier)_\(levels[0].level)"),
            condition: NSPredicate(format: "isSelected == NO"),
            failureMessage: "記録を全部消しても実感の \(levels[0].identifier) で \(levels[0].level) が選ばれたまま"
        )
        for (identifier, level) in levels {
            XCTAssertTrue(
                XCTWaiter().wait(
                    for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == NO"), object: element(app: app, identifier: "record_feeling_\(identifier)_\(level)"))],
                    timeout: timeout) == .completed,
                "記録を全部消しても実感の \(identifier) で \(level) が選ばれたまま")
        }
    }

    /// 前の日を今日として開いたままの記録の画面に、日付が変わった通知が届くと、新しい今日を選び直す。
    @MainActor
    func testDateChangeNotificationSelectsNewToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let dateLabel = element(app: app, identifier: "record_date")
        XCTAssertTrue(dateLabel.waitForExistence(timeout: timeout), "日付が出ない")
        let today = dateLabel.label

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "記録",
            identifier: "developer_menu_keep_record_screen_on_previous_day",
            observed: dateLabel,
            condition: NSPredicate(format: "label != %@", today),
            failureMessage: "開発者メニューで前の日に開いたままにしても日付が今日のまま",
            beforeFirstTap: { self.attachScreenshot(app: app, name: "developer-menu-date-change") }
        )
        attachScreenshot(app: app, name: "record-kept-on-previous-day")

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "記録",
            identifier: "developer_menu_post_significant_time_change",
            observed: dateLabel,
            condition: NSPredicate(format: "label == %@", today),
            failureMessage: "日付が変わった通知が届いても今日を選び直さない"
        )
        attachScreenshot(app: app, name: "record-after-date-change")
        XCTAssertFalse(element(app: app, identifier: "record_next_day").isEnabled, "選び直した今日から次の日へ進める")
    }

    /// 前の日を今日として開いたままの記録の画面で、アプリが前に戻ると新しい今日を選び直す。
    /// 選び直した後に前の日を選んでから前に戻っても前の日のまま (画面が覚えている今日も新しい今日に変わっている)。
    @MainActor
    func testReturningToForegroundSelectsNewToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let dateLabel = element(app: app, identifier: "record_date")
        XCTAssertTrue(dateLabel.waitForExistence(timeout: timeout), "日付が出ない")
        let today = dateLabel.label

        tapDeveloperMenuButton(
            app: app,
            screenTitle: "記録",
            identifier: "developer_menu_keep_record_screen_on_previous_day",
            observed: dateLabel,
            condition: NSPredicate(format: "label != %@", today),
            failureMessage: "開発者メニューで前の日に開いたままにしても日付が今日のまま"
        )
        let previousDay = dateLabel.label

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(waitForLabel(element: dateLabel, label: today, isEqual: true), "前に戻っても今日を選び直さない: \(dateLabel.label)")

        element(app: app, identifier: "record_previous_day").tap()
        XCTAssertTrue(waitForLabel(element: dateLabel, label: previousDay, isEqual: true), "前の日に切り替わらない")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(dateLabel.waitForExistence(timeout: timeout), "前に戻った後に日付が出ない")
        waitForUnexpectedUpdate()
        XCTAssertEqual(dateLabel.label, previousDay, "日付が変わっていないのに、前に戻ると前の日から今日へ選び直した")
    }
}
