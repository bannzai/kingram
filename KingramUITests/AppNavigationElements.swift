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
