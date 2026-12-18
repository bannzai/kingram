import XCTest

/// 「このアプリについて」の画面と、外部の AI に初めて送る前の説明と許可の画面 (issue #144) の UI テスト。
/// サーバーは呼ばず、起動引数 `-uiTestServer` の差し替え (`UITestKingramServer`) を使う。許可の答えは `-inMemoryStore` で起動ごとに消える
final class AboutAndAIConsentUITests: XCTestCase {
    /// 差し替えのサーバーが写真の解析で返すごぼうの ID (`UITestKingramServer.mealPhotoFoodIDs`)
    private let burdockID = "food:mext-8-2023:06084"
    /// 差し替えのサーバーが作る投稿の本文 (`UITestKingramServer.generatedPostText`)。UI テストのターゲットからアプリの定義を読めないため書き写す
    private let generatedPostText = "AI が作った 今日の投稿"

    override func setUp() {
        continueAfterFailure = false
    }

    /// 許可の答えを持たずに、`launchArguments` を足してアプリを起動し、記録の画面が出るまで待つ
    @MainActor
    private func launch(launchArguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore"] + launchArguments
        app.launch()
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: uiTestWaitTimeout), "記録の画面が出ない")
        return app
    }

    /// `identifier` を持つ要素 (種類を問わない) を返す
    @MainActor
    private func element(app: XCUIApplication, identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// 本文に `text` を含む投稿の行
    @MainActor
    private func postElement(app: XCUIApplication, text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "gut_post", text)).firstMatch
    }

    /// 今のスクリーンショットを `name` で添付する
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 記録の画面の左上のボタンで「このアプリについて」を開き、出るまで待つ
    @MainActor
    private func openAbout(app: XCUIApplication) {
        tapUntilMatches(
            button: navigationBar(app: app, title: "記録").buttons["record_about"],
            observed: app.navigationBars["このアプリについて"],
            condition: NSPredicate(format: "exists == true"),
            failureMessage: "「このアプリについて」を 3 回押しても出ない")
    }

    /// 記録の画面の写真の入口から「ライブラリから選ぶ」を押し、メニューが閉じるまで待つ
    @MainActor
    private func choosePhotoFromLibrary(app: XCUIApplication) {
        let photoButton = element(app: app, identifier: "record_add_meal_photo")
        XCTAssertTrue(photoButton.waitForExistence(timeout: uiTestWaitTimeout), "写真の入口が無い")
        photoButton.tap()
        let libraryButton = app.buttons["ライブラリから選ぶ"]
        XCTAssertTrue(libraryButton.waitForExistence(timeout: uiTestWaitTimeout), "ライブラリから選ぶ が無い")
        tapUntilGone(button: libraryButton, failureMessage: "ライブラリから選ぶ を 3 回押してもメニューが閉じない")
    }

    // MARK: - このアプリについて

    /// 記録の画面から「このアプリについて」を開くと、プライバシーポリシー・利用規約・問い合わせ先・成分表の出典と、AI に送る切り替え (聞く前はオフ) が並ぶ。画面を添付する。
    @MainActor
    func testAboutScreenShowsLinksAndSource() {
        let app = launch(launchArguments: [])
        openAbout(app: app)
        XCTAssertTrue(element(app: app, identifier: "about_privacy_policy").waitForExistence(timeout: uiTestWaitTimeout), "プライバシーポリシーが無い")
        XCTAssertTrue(element(app: app, identifier: "about_terms").exists, "利用規約が無い")
        XCTAssertTrue(element(app: app, identifier: "about_contact").label.contains("bannzai.app@gmail.com"), "問い合わせ先のメールアドレスが無い")
        XCTAssertEqual(element(app: app, identifier: "about_food_composition_source").label, "日本食品標準成分表（八訂）増補2023年から引用")
        XCTAssertEqual(app.switches["about_ai_consent_gutPost"].value as? String, "0", "聞く前なのに投稿の切り替えがオン")
        XCTAssertEqual(app.switches["about_ai_consent_mealPhoto"].value as? String, "0", "聞く前なのに写真の切り替えがオン")
        attachScreenshot(app: app, name: "about-screen")
    }

    /// 「このアプリについて」で投稿の切り替えをオンにすると、腸内SNS を開いた時に説明の画面を出さずにサーバーの投稿を出す。
    @MainActor
    func testAboutToggleAllowsGutPostsWithoutAsking() {
        let app = launch(launchArguments: ["-uiTestServer"])
        openAbout(app: app)
        let toggle = app.switches["about_ai_consent_gutPost"]
        XCTAssertTrue(toggle.waitForExistence(timeout: uiTestWaitTimeout), "投稿の切り替えが無い")
        // 右端を 1 回だけ押す: 行の中央 (名前の文字) は切り替えの部品から外れることがあるため、部品のある右端を押す。押し直すとオフに戻るため押し直さない
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)], timeout: uiTestWaitTimeout), .completed,
            "投稿の切り替えを押してもオンにならない")
        tapUntilGone(button: app.buttons["閉じる"], failureMessage: "閉じるを 3 回押しても閉じない")
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(postElement(app: app, text: generatedPostText).waitForExistence(timeout: uiTestWaitTimeout), "AI の投稿が並ばない")
        XCTAssertFalse(app.buttons["ai_consent_allow"].exists, "許可したのに説明の画面が出ている")
    }

    // MARK: - 腸内SNS の投稿

    /// 腸内SNS を初めて開くと説明の画面が出て、送らないを選ぶと、サーバーを呼ばずに同梱の見本の投稿 (既定の 12 件) が並ぶ。説明の画面を添付する。
    @MainActor
    func testGutPostConsentDeniedShowsSamplePosts() {
        let app = launch(launchArguments: ["-uiTestServer"])
        openTab(app: app, title: "腸内SNS")
        let denyButton = app.buttons["ai_consent_deny"]
        XCTAssertTrue(denyButton.waitForExistence(timeout: uiTestWaitTimeout), "説明の画面が出ない")
        XCTAssertTrue(app.staticTexts["その日に食べたものの名前と量"].exists, "送るものが出ない")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Anthropic の AI (Claude)")).firstMatch.exists, "送り先が出ない")
        attachScreenshot(app: app, name: "ai-consent-gut-post")
        tapUntilGone(button: denyButton, failureMessage: "送らないを 3 回押しても説明の画面が閉じない")

        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "見本の投稿が並ばない")
        XCTAssertEqual(posts.count, 12)
        // 3 秒: 差し替えのサーバーは端末の中ですぐに答えるため、送ってしまうならこの間に AI の投稿が出る
        XCTAssertFalse(postElement(app: app, text: generatedPostText).waitForExistence(timeout: 3), "送らないを選んだのに AI の投稿が出ている")
    }

    /// 腸内SNS を初めて開いた時の説明の画面で許可すると、サーバーの投稿が並ぶ。
    @MainActor
    func testGutPostConsentAllowedShowsServerPosts() {
        let app = launch(launchArguments: ["-uiTestServer"])
        openTab(app: app, title: "腸内SNS")
        let allowButton = app.buttons["ai_consent_allow"]
        XCTAssertTrue(allowButton.waitForExistence(timeout: uiTestWaitTimeout), "説明の画面が出ない")
        tapUntilGone(button: allowButton, failureMessage: "許可するを 3 回押しても説明の画面が閉じない")
        XCTAssertTrue(postElement(app: app, text: generatedPostText).waitForExistence(timeout: uiTestWaitTimeout), "許可したのに AI の投稿が並ばない")
    }

    // MARK: - 写真

    /// 写真の入口から写真を選ぶと、送る前に説明の画面が出て、送らないを選ぶと、写真を送らず候補も出ない。説明の画面を添付する。
    @MainActor
    func testMealPhotoConsentDeniedDoesNotSend() {
        let app = launch(launchArguments: ["-uiTestServer"])
        choosePhotoFromLibrary(app: app)
        let denyButton = app.buttons["ai_consent_deny"]
        XCTAssertTrue(denyButton.waitForExistence(timeout: uiTestWaitTimeout), "説明の画面が出ない")
        XCTAssertTrue(app.staticTexts["撮った写真か選んだ写真 (サーバーには保存しません)"].exists, "送るものが出ない")
        attachScreenshot(app: app, name: "ai-consent-meal-photo")
        tapUntilGone(button: denyButton, failureMessage: "送らないを 3 回押しても説明の画面が閉じない")

        // 3 秒: 差し替えのサーバーは端末の中ですぐに答えるため、送ってしまうならこの間に候補の画面が出る
        XCTAssertFalse(element(app: app, identifier: "meal_photo_candidate_\(burdockID)").waitForExistence(timeout: 3), "送らないを選んだのに候補が出ている")
        XCTAssertFalse(app.alerts["写真を読み取れませんでした"].exists, "送らないを選んだのに失敗の案内が出ている")
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").isHittable, "食材の一覧から選ぶ入口が押せない")
    }

    /// 写真の説明の画面で許可すると、写真を送り、候補の画面が出る。
    @MainActor
    func testMealPhotoConsentAllowedSends() {
        let app = launch(launchArguments: ["-uiTestServer"])
        choosePhotoFromLibrary(app: app)
        let allowButton = app.buttons["ai_consent_allow"]
        XCTAssertTrue(allowButton.waitForExistence(timeout: uiTestWaitTimeout), "説明の画面が出ない")
        tapUntilGone(button: allowButton, failureMessage: "許可するを 3 回押しても説明の画面が閉じない")
        XCTAssertTrue(element(app: app, identifier: "meal_photo_candidate_\(burdockID)").waitForExistence(timeout: uiTestWaitTimeout), "許可したのに候補が出ない")
    }
}
