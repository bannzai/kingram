import XCTest

/// サーバーを使う機能 (AI の投稿・腸の公開とフォロー・うんちの知らせ・ブロック) の UI テスト。
/// サーバーは呼ばず、起動引数 `-uiTestServer`・`-uiTestServerFailing` の差し替え (`UITestKingramServer`) を使う。
/// AI の投稿を書く Private Cloud Compute のモデルは、起動引数 `-uiTestGutPostWriter` の差し替え (`UITestGutPostWriter`) を使う。
final class ServerFeatureUITests: XCTestCase {
    /// 画面の要素を待つ秒数。15 秒: 記録の画面の UI テスト (RecordScreenTests) と同じく、CI の runner の Simulator の遅い回に合わせた余裕
    private let timeout: TimeInterval = 15

    override func setUp() {
        continueAfterFailure = false
    }

    /// `launchArgument` の差し替えのサーバーと、`additionalLaunchArguments` の起動引数でアプリを起動する。
    /// 外部の AI に送ることは許可した状態で始める (許可の説明の画面は AboutAndAIConsentUITests が確かめる)
    @MainActor
    private func launch(launchArgument: String, additionalLaunchArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-uiTestAIConsentAllowed", launchArgument] + additionalLaunchArguments
        app.launch()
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

    // MARK: - メンテナンス中

    /// 止める切り替えが入っている時は、起動するとメンテナンス中の画面だけが出て、記録の画面は出ない。画面を添付する。
    @MainActor
    func testMaintenanceScreenIsShownInsteadOfApp() {
        let app = launch(launchArgument: "-uiTestMaintenance")
        XCTAssertTrue(element(app: app, identifier: "maintenance_screen").waitForExistence(timeout: timeout), "メンテナンス中の画面が出ない")
        XCTAssertTrue(app.staticTexts["UI テストのメンテナンス中"].exists, "状態の文が出ない")
        XCTAssertTrue(app.links["お知らせを見る"].exists || app.buttons["お知らせを見る"].exists, "状態のボタンが出ない")
        XCTAssertFalse(element(app: app, identifier: "record_add_meal").exists, "メンテナンス中なのに記録の画面が出ている")
        attachScreenshot(app: app, name: "maintenance-screen")
    }

    // MARK: - 写真の入口 (issue #147)

    /// 写真から記録する機能は外したため、記録の画面に写真の入口が無く、食材の一覧から選ぶ入口だけがある。
    @MainActor
    func testRecordScreenHasNoMealPhotoEntry() {
        let app = launch(launchArgument: "-uiTestServer")
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: timeout), "食材の一覧から選ぶ入口が無い")
        XCTAssertFalse(element(app: app, identifier: "record_add_meal_photo").exists, "外した写真の入口が出ている")
    }

    // MARK: - AI の投稿 (issue #29)

    /// Private Cloud Compute が書いた投稿がタイムラインに並ぶ。開発者メニューで何も選んでいない時は、Claude の道 (`generateGutPosts`) を通らない。画面を添付する。
    @MainActor
    func testGutSNSShowsPrivateCloudComputePosts() {
        let app = launch(launchArgument: "-uiTestServer", additionalLaunchArguments: ["-uiTestGutPostWriter"])
        openTab(app: app, title: "腸内SNS")
        // KingramApp の UITestGutPostWriter が書く本文 (uiTestGutPostWriterText)。UI テストのターゲットからアプリの定義を読めないため書き写す
        XCTAssertTrue(postElement(app: app, text: "端末のモデルの道で書いた UI テストの投稿").waitForExistence(timeout: timeout), "AI の投稿が並ばない")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "gut_post").count, 1)
        // UITestKingramServer.generatedPostText。Claude の道の投稿
        XCTAssertFalse(postElement(app: app, text: "AI が作った 今日の投稿").exists, "Claude の道の投稿が出ている")
        attachScreenshot(app: app, name: "gut-sns-ai-posts")
    }

    /// 記録を変えずに引っ張って更新すると、前の投稿が残ったまま新しい投稿が足される。ほかのタブから戻っただけでは増えない。画面を添付する。
    @MainActor
    func testPullToRefreshAddsPrivateCloudComputePosts() {
        let app = launch(launchArgument: "-uiTestServer", additionalLaunchArguments: ["-uiTestGutPostWriter"])
        openTab(app: app, title: "腸内SNS")
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: timeout), "AI の投稿が並ばない")
        openTab(app: app, title: "記録")
        openTab(app: app, title: "腸内SNS")
        // 3 秒: 投稿が増えないことを確かめる待ち。差し替えのモデルは端末の中ですぐに答えるため、増えるならこの間に増える
        XCTAssertFalse(posts.element(boundBy: 1).waitForExistence(timeout: 3), "タブを開き直しただけで投稿が増えた")

        // 5 秒: 引っ張っても更新が始まらなかった時に、待ち切らずに次の回で引き直すため、timeout より短くする
        recordRepeatedOperation(
            elementName: "腸内SNS の scrollViews.firstMatch (引っ張って投稿を足す)",
            operationCount: pullToRefresh(app: app) { posts.element(boundBy: 1).waitForExistence(timeout: 5) })
        XCTAssertGreaterThanOrEqual(posts.count, 2, "引っ張っても投稿が増えない")
        // 「足した回」: UITestGutPostWriter が、その日の 2 回目からの生成で本文の後ろに足す文
        XCTAssertTrue(posts.element(boundBy: 0).label.contains("足した回"), "足した投稿が一番上に無い: \(posts.element(boundBy: 0).label)")
        XCTAssertFalse(posts.element(boundBy: posts.count - 1).label.contains("足した回"), "前の投稿が残っていない: \(posts.element(boundBy: posts.count - 1).label)")
        XCTAssertFalse(element(app: app, identifier: "gut_sns_failed").exists, "失敗の表示が出ている")
        attachScreenshot(app: app, name: "gut-sns-pulled")
    }

    /// Private Cloud Compute を使えない時 (UI テストの起動では本物のモデルを作らず、`-uiTestGutPostWriter` も渡さない) は、
    /// サーバーが答えられても Claude の道を呼ばず、同梱の見本の投稿 (既定の 12 件) が並ぶ。
    @MainActor
    func testGutSNSFallsBackToSamplePostsWithoutPrivateCloudCompute() {
        let app = launch(launchArgument: "-uiTestServer")
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: timeout), "記録の画面が出ない")
        openTab(app: app, title: "腸内SNS")
        let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
        XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: timeout), "見本の投稿が並ばない")
        XCTAssertEqual(posts.count, 12)
        XCTAssertFalse(postElement(app: app, text: "AI が作った").exists, "Claude の道の投稿が出ている")
        XCTAssertFalse(element(app: app, identifier: "gut_sns_failed").exists, "失敗の表示が出ている")
    }

    // MARK: - 公開とフォロー (issue #30)

    /// 腸の公開とフォローの画面を開き、名前を入れずに公開でき、見えるもの・見えないものの説明が出ることを確かめる。
    /// その後に ID を入れてフォローする。画面を添付する
    @MainActor
    private func publishAndFollowFriend(app: XCUIApplication) {
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let publishButton = app.buttons.matching(identifier: "gut_sharing_publish").firstMatch
        XCTAssertTrue(publishButton.waitForExistence(timeout: timeout), "公開のボタンが無い")
        XCTAssertTrue(element(app: app, identifier: "gut_sharing_visibility").exists, "見えるもの・見えないものの説明が無い")
        // 名前を入れる欄が無い: 入力欄はフォローの ID の 1 つだけ
        XCTAssertEqual(app.textFields.count, 1)
        XCTAssertTrue(element(app: app, identifier: "gut_sharing_follow_code_input").exists, "フォローの ID の入力欄が無い")
        publishButton.tap()
        XCTAssertTrue(element(app: app, identifier: "gut_sharing_my_follow_code").waitForExistence(timeout: timeout), "公開した後のフォローの ID が出ない")
        attachScreenshot(app: app, name: "gut-sharing-published")

        let input = element(app: app, identifier: "gut_sharing_follow_code_input")
        input.tap()
        input.typeText("frnd2345")
        app.buttons.matching(identifier: "gut_sharing_follow").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["フォローしました"].waitForExistence(timeout: timeout), "フォローできない")
        app.buttons["閉じる"].tap()
    }

    /// ID を入れてフォローすると「フォロー中」にその人の投稿が出て、誰の腸かの名前 (フォローの ID) は出ない。
    /// うんちの知らせは 1 回だけ出て、タブを開き直しても出ず、タイムラインの並びには入らない。フォロー中の画面と知らせの画面を添付する。
    @MainActor
    func testFollowByIDShowsFollowingPostsAndNoticeOnce() {
        let app = launch(launchArgument: "-uiTestServer", additionalLaunchArguments: ["-uiTestStoolNoticeStays"])
        publishAndFollowFriend(app: app)

        let notice = element(app: app, identifier: "stool_notice")
        XCTAssertTrue(notice.waitForExistence(timeout: timeout), "うんちの知らせが出ない")
        // 旅立った菌の個数は数字で出さない (issue #121)
        XCTAssertTrue(notice.label.contains("菌たちが旅立った"), "うんちの知らせの文が違う: \(notice.label)")
        XCTAssertNil(notice.label.firstMatch(of: /[0-9０-９]/), "うんちの知らせに数字が出ている: \(notice.label)")
        // フォローした人が形も知らせている (差し替えのサーバーの知らせはバナナ) ため、💩 とバナナの雨が降る (issue #154)
        let lastRain = element(app: app, identifier: "stool_rain_last")
        XCTAssertTrue(waitForValue(element: lastRain, value: "1 💩🍌"), "フォローした人の知らせで降る雨の絵文字が違う: \(lastRain.value as? String ?? "")")
        attachScreenshot(app: app, name: "stool-notice")
        notice.tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: timeout), "押しても知らせが消えない")

        app.segmentedControls.buttons["フォロー中"].tap()
        let friendPost = postElement(app: app, text: "フォロー先の菌の 投稿")
        XCTAssertTrue(friendPost.waitForExistence(timeout: timeout), "フォロー中に投稿が出ない")
        XCTAssertFalse(friendPost.label.contains("FRND2345"), "投稿に誰の腸かが出ている: \(friendPost.label)")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "gut_post").count, 1, "知らせがタイムラインに並んでいる")
        attachScreenshot(app: app, name: "gut-sns-following")

        // 開き直しても同じ知らせは出ない (5 秒: 開いた時の受け取りが終わって知らせが出るなら出るまでの余裕)
        openTab(app: app, title: "記録")
        openTab(app: app, title: "腸内SNS")
        XCTAssertTrue(friendPost.waitForExistence(timeout: timeout), "開き直した後にフォロー中の投稿が出ない")
        XCTAssertFalse(notice.waitForExistence(timeout: 5), "開き直した後に同じ知らせがもう一度出た")
    }

    /// 公開すると、フォローした人へのうんちの知らせの 2 つの設定が出て、どちらも切で始まる。形も知らせる設定は、うんちを知らせる設定を入れるまで押せない。
    /// うんちを知らせる設定を切にすると、形も知らせる設定も切に戻る (issue #154)。設定の画面を添付する。
    @MainActor
    func testStoolNoticeSettingsStartOffAndFormNeedsNotice() {
        let app = launch(launchArgument: "-uiTestServer")
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let publishButton = app.buttons.matching(identifier: "gut_sharing_publish").firstMatch
        XCTAssertTrue(publishButton.waitForExistence(timeout: timeout), "公開のボタンが無い")
        let noticeToggle = app.switches["gut_sharing_stool_notice_toggle"]
        let formToggle = app.switches["gut_sharing_stool_form_notice_toggle"]
        XCTAssertFalse(noticeToggle.exists, "公開する前にうんちの知らせの設定が出ている")
        publishButton.tap()
        XCTAssertTrue(noticeToggle.waitForExistence(timeout: timeout), "公開した後にうんちを知らせる設定が出ない")
        XCTAssertEqual(noticeToggle.value as? String, "0", "うんちを知らせる設定が切で始まらない")
        XCTAssertEqual(formToggle.value as? String, "0", "形も知らせる設定が切で始まらない")
        XCTAssertFalse(formToggle.isEnabled, "うんちを知らせる前に形も知らせる設定が押せる")

        // 切り替えの部品は右端にあり、要素の中央 (名前の文字) を押しても切り替わらないため、右端を押す
        noticeToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(element: noticeToggle, value: "1"), "うんちを知らせる設定が入らない")
        XCTAssertTrue(formToggle.isEnabled, "うんちを知らせる設定を入れても形も知らせる設定が押せない")
        formToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(element: formToggle, value: "1"), "形も知らせる設定が入らない")
        attachScreenshot(app: app, name: "gut-sharing-stool-notice-settings")

        noticeToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(element: noticeToggle, value: "0"), "うんちを知らせる設定が切にならない")
        XCTAssertTrue(waitForValue(element: formToggle, value: "0"), "うんちを知らせる設定を切にしても形も知らせる設定が切に戻らない")
    }

    /// `element` の値が `value` になるまで待ち、なったかを返す
    @MainActor
    private func waitForValue(element: XCUIElement, value: String) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)], timeout: timeout) == .completed
    }

    /// 公開の状態を読めなかった時は、読めなかったことと読み直すボタンが出て、公開のボタンは出ない。読み直して読めると公開のボタンが出る。
    @MainActor
    func testSharingSheetShowsReloadWhenMyPublicGutLoadFails() {
        let app = launch(launchArgument: "-uiTestServerFailing")
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let reloadButton = app.buttons.matching(identifier: "gut_sharing_reload_my_public_gut").firstMatch
        XCTAssertTrue(reloadButton.waitForExistence(timeout: timeout), "読み直すボタンが出ない")
        XCTAssertTrue(app.staticTexts["公開の状態を読めませんでした もう一度お試しください"].exists, "読めなかったことが出ない")
        XCTAssertFalse(app.buttons.matching(identifier: "gut_sharing_publish").firstMatch.exists, "読めていないのに公開のボタンが出ている")
        attachScreenshot(app: app, name: "gut-sharing-load-failed")
        reloadButton.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "gut_sharing_publish").firstMatch.waitForExistence(timeout: timeout), "読み直した後に公開のボタンが出ない")
        XCTAssertTrue(app.buttons.matching(identifier: "gut_sharing_delete_my_data").firstMatch.isEnabled, "読み直した後もデータの削除が押せない")
        XCTAssertFalse(app.staticTexts["公開の状態を読めませんでした もう一度お試しください"].exists, "読み直して読めた後も、読めなかったことが残っている")
    }

    /// 公開した後に、フォローの ID を自分で選んだ ID に変えられる (issue #90)。ほかの人が使っている ID は使われていることが、変えられる回数を使い切った時は使い切ったことが出て、変わらない。
    /// 選び直す欄とボタンは公開した後だけ出る
    @MainActor
    func testChangeFollowCodeAfterPublishing() {
        let app = launch(launchArgument: "-uiTestServer")
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let publishButton = app.buttons.matching(identifier: "gut_sharing_publish").firstMatch
        XCTAssertTrue(publishButton.waitForExistence(timeout: timeout), "公開のボタンが無い")
        XCTAssertFalse(element(app: app, identifier: "gut_sharing_my_follow_code_input").exists, "公開する前に ID を選ぶ欄が出ている")
        publishButton.tap()
        let myFollowCode = element(app: app, identifier: "gut_sharing_my_follow_code")
        XCTAssertTrue(myFollowCode.waitForExistence(timeout: timeout), "公開した後のフォローの ID が出ない")

        let input = element(app: app, identifier: "gut_sharing_my_follow_code_input")
        let changeButton = app.buttons.matching(identifier: "gut_sharing_change_follow_code").firstMatch
        input.tap()
        input.typeText("ab")
        XCTAssertFalse(changeButton.isEnabled, "2 文字で ID を変えるボタンが押せる")
        input.typeText("c")
        XCTAssertFalse(changeButton.isEnabled, "3 文字で ID を変えるボタンが押せる")
        input.typeText("d")
        XCTAssertTrue(changeButton.isEnabled, "4 文字で ID を変えるボタンが押せない")
        changeButton.tap()
        XCTAssertTrue(app.staticTexts["ID を変えました"].waitForExistence(timeout: timeout), "ID を変えられない")
        XCTAssertTrue(myFollowCode.label.hasSuffix("ABCD"), "フォローの ID が ABCD でない: \(myFollowCode.label)")
        attachScreenshot(app: app, name: "gut-sharing-changed-follow-code")

        input.tap()
        input.typeText("frnd2345")
        changeButton.tap()
        XCTAssertTrue(app.staticTexts["その ID はほかの人が使っています"].waitForExistence(timeout: timeout), "使われている ID の案内が出ない")
        XCTAssertTrue(myFollowCode.label.hasSuffix("ABCD"), "フォローの ID が ABCD でない: \(myFollowCode.label)")

        input.tap()
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "frnd2345".count) + "full2345")
        changeButton.tap()
        XCTAssertTrue(app.staticTexts["ID を変えられる回数を使い切りました 公開し直すと また変えられます"].waitForExistence(timeout: timeout), "変えられる回数を使い切った案内が出ない")
        XCTAssertTrue(myFollowCode.label.hasSuffix("ABCD"), "フォローの ID が ABCD でない: \(myFollowCode.label)")
    }

    /// 公開している腸に無い ID を入れると、見つからないことが出て、フォローしない。
    @MainActor
    func testFollowUnknownIDShowsNotFound() {
        let app = launch(launchArgument: "-uiTestServer")
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let input = element(app: app, identifier: "gut_sharing_follow_code_input")
        XCTAssertTrue(input.waitForExistence(timeout: timeout), "フォローの ID の入力欄が無い")
        input.tap()
        input.typeText("ZZZZ2345")
        app.buttons.matching(identifier: "gut_sharing_follow").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["その ID の腸は見つかりませんでした"].waitForExistence(timeout: timeout), "見つからない案内が出ない")
        XCTAssertFalse(app.staticTexts["フォローしました"].exists, "見つからない ID でフォローした")
    }

    /// フォローできる人の数の上限までもうフォローしている時は、5 人までであることが出て、フォローしない (issue #154)。画面を添付する
    @MainActor
    func testFollowOverLimitShowsLimitMessage() {
        let app = launch(launchArgument: "-uiTestServer")
        openTab(app: app, title: "腸内SNS")
        let sharingButton = element(app: app, identifier: "gut_sns_sharing")
        XCTAssertTrue(sharingButton.waitForExistence(timeout: timeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let input = element(app: app, identifier: "gut_sharing_follow_code_input")
        XCTAssertTrue(input.waitForExistence(timeout: timeout), "フォローの ID の入力欄が無い")
        input.tap()
        input.typeText("LIMT2345")
        app.buttons.matching(identifier: "gut_sharing_follow").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["フォローできるのは 5 人までです"].waitForExistence(timeout: timeout), "フォローの上限の案内が出ない")
        XCTAssertFalse(app.staticTexts["フォローしました"].exists, "上限なのにフォローした")
        attachScreenshot(app: app, name: "gut-sharing-following-limit")
    }

    /// フォロー中の投稿を長押ししてブロックすると、その人の投稿が出なくなる。ブロックの後の読み直しが失敗しても (`-uiTestServer` は失敗させる)、前に受け取った投稿を出したままにしない。
    @MainActor
    func testBlockHidesPosts() {
        let app = launch(launchArgument: "-uiTestServer", additionalLaunchArguments: ["-uiTestStoolNoticeStays"])
        publishAndFollowFriend(app: app)
        let notice = element(app: app, identifier: "stool_notice")
        if notice.waitForExistence(timeout: timeout) {
            notice.tap()
        }
        app.segmentedControls.buttons["フォロー中"].tap()
        let friendPost = postElement(app: app, text: "フォロー先の菌の 投稿")
        XCTAssertTrue(friendPost.waitForExistence(timeout: timeout), "フォロー中に投稿が出ない")
        friendPost.press(forDuration: 1)
        // 確かめの選択肢は、iOS が同じ名前のボタンを 2 つの要素として出すことがあるため (run 47535756774)、最初の 1 つを押す
        let blockButton = app.buttons["この腸をブロックする"].firstMatch
        XCTAssertTrue(blockButton.waitForExistence(timeout: timeout), "ブロックの選択が出ない")
        blockButton.tap()
        XCTAssertTrue(element(app: app, identifier: "gut_sns_following_empty").waitForExistence(timeout: timeout), "ブロックした後もフォロー中が空にならない")
        XCTAssertFalse(friendPost.exists, "ブロックした人の投稿が出ている")
    }

    /// フォロー中の投稿を長押しして通報すると「通報しました」と出て、その日の通報の上限に達した後の通報は、押し直しを促さず明日まで通報できないことが出る (issue #154)。
    /// `-uiTestServer` は 2 回目の通報を上限として断る
    @MainActor
    func testReportOverDailyLimitShowsLimitMessage() {
        let app = launch(launchArgument: "-uiTestServer", additionalLaunchArguments: ["-uiTestStoolNoticeStays"])
        publishAndFollowFriend(app: app)
        let notice = element(app: app, identifier: "stool_notice")
        if notice.waitForExistence(timeout: timeout) {
            notice.tap()
        }
        app.segmentedControls.buttons["フォロー中"].tap()
        let friendPost = postElement(app: app, text: "フォロー先の菌の 投稿")
        XCTAssertTrue(friendPost.waitForExistence(timeout: timeout), "フォロー中に投稿が出ない")
        friendPost.press(forDuration: 1)
        // 確かめの選択肢は、iOS が同じ名前のボタンを 2 つの要素として出すことがあるため (run 47535756774)、最初の 1 つを押す
        let reportButton = app.buttons["通報する"].firstMatch
        XCTAssertTrue(reportButton.waitForExistence(timeout: timeout), "通報の選択が出ない")
        reportButton.tap()
        XCTAssertTrue(app.staticTexts["通報しました"].waitForExistence(timeout: timeout), "通報できた時の案内が出ない")

        XCTAssertTrue(friendPost.waitForExistence(timeout: timeout), "通報した後にフォロー中の投稿が出ない")
        friendPost.press(forDuration: 1)
        XCTAssertTrue(reportButton.waitForExistence(timeout: timeout), "2 回目の通報の選択が出ない")
        reportButton.tap()
        XCTAssertTrue(app.staticTexts["今日はこれ以上通報できません 明日またお試しください"].waitForExistence(timeout: timeout), "通報の上限の案内が出ない")
        XCTAssertFalse(app.staticTexts["通信できませんでした もう一度お試しください"].exists, "上限なのに押し直しを促している")
        attachScreenshot(app: app, name: "gut-sns-report-daily-limit")
    }

    /// 招待のリンクを開くと、腸内SNS に移ってフォローしてよいかを聞き、確かめてフォローすると、フォロー中にその人の投稿が出る。
    /// 確かめる前はフォローしない (リンクは誰でも作れるため)
    @MainActor
    func testInvitationLinkFollowsAfterConfirmation() {
        let app = launch(launchArgument: "-uiTestServer")
        XCTAssertTrue(element(app: app, identifier: "record_add_meal").waitForExistence(timeout: timeout), "記録の画面が出ない")
        app.open(URL(string: "kingram://follow?code=FRND2345")!)
        // 確かめの選択肢には identifier が付かない (run 47543147128 の UI の階層) ため、確かめの中の名前で探す
        let followButton = app.sheets.buttons["フォローする"].firstMatch
        XCTAssertTrue(followButton.waitForExistence(timeout: timeout), "フォローしてよいかの確かめが出ない")
        XCTAssertFalse(postElement(app: app, text: "フォロー先の菌の 投稿").exists, "確かめる前にフォローしている")
        followButton.tap()
        XCTAssertTrue(
            postElement(app: app, text: "フォロー先の菌の 投稿").waitForExistence(timeout: timeout), "招待のリンクを開いてもフォロー中に投稿が出ない")
        XCTAssertTrue(app.staticTexts["招待のリンクの腸をフォローしました"].exists, "フォローした案内が出ない")
    }
}
