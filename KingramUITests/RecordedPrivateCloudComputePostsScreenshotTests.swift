import XCTest

/// macOS で本物の Private Cloud Compute に書かせて録った投稿 (`RecordedPrivateCloudComputePosts.json`) を、iOS の腸内SNS の画面に出して撮る UI テスト。
/// Simulator と CI の runner では Private Cloud Compute を呼べないため、モデルの答えだけを録ったものに差し替える (アプリの `UITestRecordedGutPostWriter`)。
/// 録り直す時は、余った Mac で `tools/gut-post-comparison` の pcc を動かし、`pcc-runs.json` の成功した回の `drafts` を日ごとに入れる
final class RecordedPrivateCloudComputePostsScreenshotTests: XCTestCase {
    /// 録った 1 日ぶん。`RecordedPrivateCloudComputePosts.json` の 1 件
    private struct RecordedDay: Decodable {
        /// 録った投稿の下書き 1 件 (アプリの `GutPostDraft` と同じ形。UI テストのターゲットからアプリの定義を読めないため書く)
        struct Draft: Codable {
            /// 投稿した菌の名前
            var authorName: String
            /// @ の後ろ
            var authorHandle: String
            /// 同梱の菌の ID
            var authorBacteriumID: String
            /// 本文
            var text: String
        }

        /// 見本の記録の ID (`tools/gut-post-comparison/requests.json` の id)
        var id: String
        /// どんな日の記録か
        var note: String
        /// 生成 1 回ぶんの下書きの並びを、成功した回の数だけ並べたもの
        var runs: [[Draft]]
    }

    /// 1 つ失敗したら、その先の操作を続けない (前の画面が出ていないまま次の画面を撮らないため)
    override func setUp() {
        continueAfterFailure = false
    }

    /// 同梱の `RecordedPrivateCloudComputePosts.json` を読む
    private func recordedDays() throws -> [RecordedDay] {
        try JSONDecoder().decode(
            [RecordedDay].self,
            from: Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: "RecordedPrivateCloudComputePosts", withExtension: "json"))))
    }

    /// `runs` を録った下書きとして渡し、差し替えのサーバーでアプリを起動する。外部の AI に送ることは許可した状態で始める
    @MainActor
    private func launch(runs: [[RecordedDay.Draft]]) throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-inMemoryStore", "-uiTestAIConsentAllowed", "-uiTestServer",
            "-uiTestRecordedGutPostRuns", try JSONEncoder().encode(runs).base64EncodedString(),
        ]
        app.launch()
        return app
    }

    /// 今のスクリーンショットを `name` で添付する
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 録った日ごとに、1 回目の生成の投稿が「自分の腸」に並んだ画面を撮る。2 回ぶん以上録った日は、引っ張って別の回の投稿を足した画面と、下へ送った画面も撮る
    @MainActor
    func testCaptureMyGutTimelineOfEachRecordedDay() throws {
        for day in try recordedDays() {
            let app = try launch(runs: day.runs)
            openTab(app: app, title: "腸内SNS")
            let posts = app.descendants(matching: .any).matching(identifier: "gut_post")
            XCTAssertTrue(posts.firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "「\(day.id)」の投稿が並ばない")
            let firstText = try XCTUnwrap(day.runs.first?.first?.text.split(separator: "\n").first.map(String.init))
            XCTAssertTrue(
                posts.matching(NSPredicate(format: "label CONTAINS %@", firstText)).firstMatch.exists,
                "「\(day.id)」の録った投稿「\(firstText)」が出ていない")
            attachScreenshot(app: app, name: "pcc-\(day.id)-1")
            if day.runs.count > 1 {
                let firstCount = posts.count
                recordRepeatedOperation(
                    elementName: "腸内SNS の scrollViews.firstMatch (引っ張って録った投稿を足す)",
                    operationCount: pullToRefresh(app: app) {
                        // 5 秒: 引っ張っても更新が始まらなかった時に、待ち切らずに次の回で引き直すため
                        posts.element(boundBy: firstCount).waitForExistence(timeout: 5)
                    })
                XCTAssertGreaterThan(posts.count, firstCount, "「\(day.id)」で引っ張っても投稿が増えない")
                attachScreenshot(app: app, name: "pcc-\(day.id)-2-pulled")
                app.scrollViews.firstMatch.swipeUp()
                attachScreenshot(app: app, name: "pcc-\(day.id)-3-pulled-scrolled")
            }
            app.terminate()
        }
    }

    /// 腸を公開してフォローし、フォローした人のお通じの知らせと、「フォロー中」に並んだ録った投稿、投稿を長押しした時の通報とブロックの選択を撮る。
    /// 自分の腸には 1 件目の日の投稿を、フォローした人の投稿には 2 件目の日の投稿を出す (アプリは渡した並びの最後の回をフォローした人の投稿にする)
    @MainActor
    func testCaptureFollowingTimelineWithRecordedPosts() throws {
        let days = try recordedDays()
        let friendRun = try XCTUnwrap(days.dropFirst().first?.runs.first)
        let app = try launch(runs: [XCTUnwrap(days.first?.runs.first), friendRun])
        openTab(app: app, title: "腸内SNS")
        let sharingButton = app.descendants(matching: .any).matching(identifier: "gut_sns_sharing").firstMatch
        XCTAssertTrue(sharingButton.waitForExistence(timeout: uiTestWaitTimeout), "腸の公開とフォローの入口が無い")
        sharingButton.tap()
        let publishButton = app.buttons.matching(identifier: "gut_sharing_publish").firstMatch
        XCTAssertTrue(publishButton.waitForExistence(timeout: uiTestWaitTimeout), "公開のボタンが無い")
        attachScreenshot(app: app, name: "pcc-follow-1-sharing-before-publish")
        publishButton.tap()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "gut_sharing_my_follow_code").firstMatch.waitForExistence(timeout: uiTestWaitTimeout),
            "公開した後のフォローの ID が出ない")
        let input = app.descendants(matching: .any).matching(identifier: "gut_sharing_follow_code_input").firstMatch
        input.tap()
        input.typeText("frnd2345")
        app.buttons.matching(identifier: "gut_sharing_follow").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["フォローしました"].waitForExistence(timeout: uiTestWaitTimeout), "フォローできない")
        attachScreenshot(app: app, name: "pcc-follow-2-sharing-published-and-followed")
        app.buttons["閉じる"].tap()

        let notice = app.descendants(matching: .any).matching(identifier: "stool_notice").firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: uiTestWaitTimeout), "お通じの知らせが出ない")
        attachScreenshot(app: app, name: "pcc-follow-3-stool-notice")
        notice.tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: uiTestWaitTimeout), "押しても知らせが消えない")

        app.segmentedControls.buttons["フォロー中"].tap()
        let friendText = try XCTUnwrap(friendRun.first?.text.split(separator: "\n").first.map(String.init))
        let friendPost = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "gut_post", friendText)).firstMatch
        XCTAssertTrue(friendPost.waitForExistence(timeout: uiTestWaitTimeout), "フォロー中に録った投稿「\(friendText)」が出ない")
        attachScreenshot(app: app, name: "pcc-follow-4-following")
        friendPost.press(forDuration: 1)
        XCTAssertTrue(app.buttons["この腸をブロックする"].firstMatch.waitForExistence(timeout: uiTestWaitTimeout), "通報とブロックの選択が出ない")
        attachScreenshot(app: app, name: "pcc-follow-5-report-and-block")
    }
}
