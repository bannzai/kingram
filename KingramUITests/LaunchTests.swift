import XCTest

/// 起動すると画面の下の標準のタブバーに 5 つのタブが並び、各タブでその画面がナビゲーションバーのタイトル付きで出ることの UI テスト。
final class LaunchTests: XCTestCase {
    /// 左から順のタブの名前 (各タブの画面のナビゲーションバーのタイトルも同じ名前) と、スクリーンショットの名前に使う英字の名前
    private let tabs: [(title: String, slug: String)] = [
        ("記録", "record"),
        ("つながり", "connection"),
        ("菌", "bacteria"),
        ("ふりかえり", "review"),
        ("腸内SNS", "gut_sns"),
    ]

    /// 起動直後にタブバーが画面の下半分にあり、5 つのタブだけが左から順に並ぶ (「その他」にまとまらない) ことを確かめ、
    /// 各タブを押してその画面のナビゲーションバーにタイトルと開発者メニューを開くボタンが出ることと、画面ごとのスクリーンショットをテスト結果に添付する。
    @MainActor
    func testEachTabShowsItsScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        let tabBar = app.tabBars.firstMatch
        // 5 秒: CI の runner の Simulator でアプリの初回の起動が画面に出るまでの余裕
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "標準のタブバーが無い")
        XCTAssertGreaterThan(tabBar.frame.minY, app.windows.firstMatch.frame.height / 2, "タブバーが画面の下に無い")
        // タブの数と並びで確かめる (「その他」の文字は端末の言語で変わるため、文字では探さない)
        let buttons = tabBar.buttons.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(buttons.map(\.label), tabs.map(\.title), "タブバーのタブが 5 つの順に並んでいない")
        for button in buttons {
            XCTAssertTrue(button.isHittable, "タブ「\(button.label)」が画面に出ていない")
        }
        for (index, tab) in tabs.enumerated() {
            openTab(app: app, title: tab.title)
            XCTAssertTrue(
                navigationBar(app: app, title: tab.title).buttons["developer_menu_open"].exists, "タブ「\(tab.title)」のナビゲーションバーに開発者メニューを開くボタンが無い")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "tab-\(index + 1)-\(tab.slug)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// 端末をダークモードにして起動し、5 つのタブと、つながりのタブで健康への作用に切り替えた画面のスクリーンショットをテスト結果に添付する。
    /// 文字・背景を標準の色にし、上に文字を載せる塗りを標準の塗りにしたことを、ダークモードの画面の画像で確かめるため。
    /// 各タブでナビゲーションバーのタイトルが出ることも確かめる。
    @MainActor
    func testEachTabInDarkMode() {
        XCUIDevice.shared.appearance = .dark
        // ほかの UI テストをライトモードの見た目で撮るため、端末の見た目をライトに戻す
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.appearance = .light
        }
        let app = XCUIApplication()
        // 見本の記録を入れずに撮ると、ふりかえりの表や記録の行の塗りが画面に出ないため、開発者メニューで見本の記録を入れてから撮る
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        openTab(app: app, title: "記録")
        navigationBar(app: app, title: "記録").buttons["developer_menu_open"].tap()
        let insertButton = app.buttons["developer_menu_insert_sample_records"]
        // 5 秒: CI の runner の Simulator でシートが出きるまでの余裕
        XCTAssertTrue(insertButton.waitForExistence(timeout: 5), "見本の記録を入れるボタンが無い")
        insertButton.tap()
        app.buttons["developer_menu_close"].tap()
        for (index, tab) in tabs.enumerated() {
            openTab(app: app, title: tab.title)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "dark-tab-\(index + 1)-\(tab.slug)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        openTab(app: app, title: "つながり")
        app.segmentedControls["connection_page_picker"].buttons["健康への作用"].tap()
        XCTAssertTrue(navigationBar(app: app, title: "健康への作用").waitForExistence(timeout: 5), "切り替えでタイトルが健康への作用に変わらない")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "dark-health-effect"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// どのタブの画面からも、ナビゲーションバーの右のボタンで開発者メニューを開いて閉じられる。
    @MainActor
    func testDeveloperMenuOpensFromEveryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"]
        app.launch()
        for title in tabs.map(\.title) {
            openTab(app: app, title: title)
            navigationBar(app: app, title: title).buttons["developer_menu_open"].tap()
            let closeButton = app.buttons["developer_menu_close"]
            XCTAssertTrue(closeButton.waitForExistence(timeout: 5), "タブ「\(title)」から開発者メニューが開かない")
            closeButton.tap()
            XCTAssertTrue(closeButton.waitForNonExistence(timeout: 5), "タブ「\(title)」で開発者メニューが閉じない")
        }
    }
}
