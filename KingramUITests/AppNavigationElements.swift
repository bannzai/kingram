import XCTest

/// 画面の下の標準のタブバーで、`title` の名前のタブのボタンを返す。標準のタブバーのボタンには identifier を付けられないため、名前で探す
@MainActor
func tabBarButton(app: XCUIApplication, title: String) -> XCUIElement {
    app.tabBars.buttons[title]
}

/// タイトルが `title` の標準のナビゲーションバーを返す。ナビゲーションバーの identifier はタイトルの文字になる
@MainActor
func navigationBar(app: XCUIApplication, title: String) -> XCUIElement {
    app.navigationBars[title]
}

/// UI テストが画面の要素や画面の状態の変化を待つ上限の秒数。
/// 20 秒: CI の runner が詰まった run 47665109793 では、テストのコードが無い区間で XCUITest が 14〜19 秒止まり (73.22 秒→90.94 秒、96.24 秒→115.08 秒)、
/// 5 秒の待ちで「記録」のタブを押してから 10.6 秒後もナビゲーションバーが切り替わっていなかった。その止まりの最大の 19 秒を上回る値にする。
/// 上限なので、要素がすぐ出る時の所要時間は変わらない。止まりが 19 秒を超えて落ちた run が出たら、その run の止まりの秒数で見直す
let uiTestWaitTimeout: TimeInterval = 20

/// タブバーの `title` のタブを押し、そのタイトルのナビゲーションバーが出るまで待つ。
@MainActor
func openTab(app: XCUIApplication, title: String, file: StaticString = #filePath, line: UInt = #line) {
    let button = tabBarButton(app: app, title: title)
    XCTAssertTrue(button.waitForExistence(timeout: uiTestWaitTimeout), "タブ「\(title)」が無い", file: file, line: line)
    button.tap()
    XCTAssertTrue(navigationBar(app: app, title: title).waitForExistence(timeout: uiTestWaitTimeout), "タブ「\(title)」のナビゲーションバーが出ない", file: file, line: line)
}

/// 開発者メニューの調整値を既定値に戻し、開いていなければ開いてから戻す。
/// 調整値の上書きは端末の設定に残り、起動引数 `-inMemoryStore` では消えないため、ほかの UI テストに持ち越さないようにテストの初めと終わりで呼ぶ。
@MainActor
func resetTuning(app: XCUIApplication) {
    let resetButton = app.buttons["developer_menu_reset_tuning"]
    if !resetButton.exists {
        // 記録のタブのナビゲーションバーのボタン。ほかのタブを開いた後は、タブごとのナビゲーションバーに同じ識別子のボタンが並ぶため、タブで絞る
        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
    }
    XCTAssertTrue(resetButton.waitForExistence(timeout: uiTestWaitTimeout), "既定値に戻すボタンが無い")
    resetButton.tap()
}

/// 開いている開発者メニューで「直近 7 日分の見本の記録を入れる」を押し、食べたものの件数が 0 件でなくなるまで待つ。
/// CI の runner では、合成したタップがアプリに効かないことがある。run 48028178749 の 1 回目では、タップの後も件数が 4 種類とも 0 件のままで、
/// 押した表示も出なかった (https://github.com/bannzai/kingram/issues/61#issuecomment-7515975225 )。
/// 効かなかった時は同じボタンを押し直す。見本の記録は何回入れても 1 組になるため、押し直しても二重に入らない。
/// 押した回数の上限 3 回: 効かなかったタップは 1 回だけ観測しており、2 回続けて効かない時はボタンの側の不具合として落とす
@MainActor
func insertSampleRecordsInDeveloperMenu(app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let insertButton = app.buttons["developer_menu_insert_sample_records"]
    XCTAssertTrue(insertButton.waitForExistence(timeout: uiTestWaitTimeout), "見本の記録を入れるボタンが無い", file: file, line: line)
    let mealCount = app.staticTexts["developer_menu_count_meals"]
    for _ in 0..<3 {
        insertButton.tap()
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "0 件"), object: mealCount)], timeout: uiTestWaitTimeout) == .completed {
            return
        }
    }
    XCTFail("見本の記録を入れるボタンを 3 回押しても食べたものが 0 件のまま: \(mealCount.label)", file: file, line: line)
}

/// 開いている開発者メニューで、調整値「食物繊維 1 g あたりに集まる菌の数」の増やすボタンを押し、集めた菌の数が変わるまで待つ。見本の記録が入っている前提。
/// 合成したタップが効かないことがある点と押した回数の上限 3 回は `insertSampleRecordsInDeveloperMenu` と同じ。
/// 押し直すのは、押してから `uiTestWaitTimeout` の間に数が変わらなかった時だけ。押し直した後に前のタップが遅れて効くと 2 段増えるが、呼び出し側は「増えた」ことだけを確かめる
@MainActor
func increaseBacteriaPerFiberGramInDeveloperMenu(app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let stepper = app.steppers["developer_menu_tuning_bacteriaPerFiberGram"]
    XCTAssertTrue(stepper.waitForExistence(timeout: uiTestWaitTimeout), "調整値の行が無い", file: file, line: line)
    let collected = app.staticTexts["developer_menu_collected_bacteria"]
    let collectedBefore = collected.label
    for _ in 0..<3 {
        // 1 番目のボタンが減らす、2 番目のボタンが増やす (ボタンの名前は端末の言語で変わるため、順で選ぶ)
        stepper.buttons.element(boundBy: 1).tap()
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", collectedBefore), object: collected)], timeout: uiTestWaitTimeout) == .completed {
            return
        }
    }
    XCTFail("調整値を増やすボタンを 3 回押しても集めた菌の数が変わらない: \(collected.label)", file: file, line: line)
}
