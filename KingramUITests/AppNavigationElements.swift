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

/// タブバーの `title` のタブを押し、そのタイトルのナビゲーションバーが出るまで待つ。
/// 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕 (各 UI テストが使ってきた待ち時間と同じ)
@MainActor
func openTab(app: XCUIApplication, title: String, file: StaticString = #filePath, line: UInt = #line) {
    let button = tabBarButton(app: app, title: title)
    XCTAssertTrue(button.waitForExistence(timeout: 5), "タブ「\(title)」が無い", file: file, line: line)
    button.tap()
    XCTAssertTrue(navigationBar(app: app, title: title).waitForExistence(timeout: 5), "タブ「\(title)」のナビゲーションバーが出ない", file: file, line: line)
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
    // 5 秒: CI の runner の Simulator でシートが出きるまでの余裕
    XCTAssertTrue(resetButton.waitForExistence(timeout: 5), "既定値に戻すボタンが無い")
    resetButton.tap()
}
