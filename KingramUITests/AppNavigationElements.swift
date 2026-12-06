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
