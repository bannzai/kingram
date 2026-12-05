import Foundation
import Testing
import UIKit

@testable import Kingram

/// 投稿の生成の答えを決めておき、呼ばれた回数と依頼を数える `KingramServer`。投稿の生成と知らせ以外の操作は使わない。
private final class CountingKingramServer: KingramServer {
    /// 投稿の生成の答え。nil の時は通信に失敗する
    var gutPostAnswer: GutPostAnswer?
    /// 投稿の生成が呼ばれた時の依頼 (呼ばれた順)
    private(set) var receivedRequests: [GutPostRequest] = []

    /// 通信の失敗
    struct Failure: Error {}

    /// `gutPostAnswer` の答えで作る。class には memberwise init が無いため書く (呼ばれた回数を数えるため class にしている)
    init(gutPostAnswer: GutPostAnswer?) {
        self.gutPostAnswer = gutPostAnswer
    }

    /// 依頼を覚えて、決めておいた答えを返すか失敗する
    func generateGutPosts(request: GutPostRequest) async throws -> GutPostAnswer {
        receivedRequests.append(request)
        guard let gutPostAnswer else { throw Failure() }
        return gutPostAnswer
    }

    /// 使わない
    func analyzeMealPhoto(jpegData: Data) async throws -> MealPhotoAnswer { throw Failure() }
    /// 使わない
    func fetchMyPublicGut() async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func publishGut() async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func unpublishGut() async throws { throw Failure() }
    /// 使わない
    func noticeStool(departedCount: Int) async throws { throw Failure() }
    /// 使わない
    func followGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func unfollowGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func blockGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func reportGut(followCode: String, postID: String) async throws { throw Failure() }
    /// 使わない
    func fetchFollowingFeed() async throws -> FollowingFeed { throw Failure() }
    /// 使わない
    func deleteMyData() async throws { throw Failure() }
}

/// サーバーを使う機能 (AI の投稿・写真・招待のリンク・メンテナンス中・お通じの知らせ) の、端末の側の計算のテスト。
@MainActor
struct ServerFeatureTests {
    /// 同梱のデータ
    let master: Master
    /// 日の区切りを UTC にした暦
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-12-05 00:00 (UTC)
    let startOfToday = Date(timeIntervalSince1970: 1_796_428_800)
    /// 同梱の見本の投稿
    let samplePosts: [GutPost]

    /// 同梱のデータと見本の投稿を読む
    init() throws {
        master = try loadBundledJSON(type: Master.self, resource: "Master")
        samplePosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
    }

    /// 今日 (2026-12-05 UTC) の 1 日
    var todayInterval: DateInterval { DateInterval(start: startOfToday, duration: 24 * 60 * 60) }

    /// 本文が `text` の投稿 1 件
    func post(text: String) -> GutPost {
        GutPost(id: UUID(), author: GutPostAuthor(name: "ビフィズス菌", handle: "bifido", bacteriumID: nil), text: text, postedDateTime: startOfToday)
    }

    /// 毎回別のファイルに置く投稿の置き場所 (テストどうしで持ち越さないため)
    func temporaryCache() -> GutPostCache {
        GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "ServerFeatureTests-\(UUID().uuidString).json"))
    }

    /// `server` に頼む `ServerGutPostSource`。今の時刻は今日の正午
    func source(server: CountingKingramServer?, cache: GutPostCache) -> ServerGutPostSource {
        ServerGutPostSource(
            server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: cache,
            now: { [startOfToday] in startOfToday.addingTimeInterval(12 * 60 * 60) })
    }

    // MARK: - AI に送る依頼

    /// Functions に送る内容に、お通じの形と実感が入らない。送るのはその日の食べたもの (名前と量)・歩いた分数・旅立った菌の数だけ。
    @Test func gutPostRequestDoesNotContainStoolFormOrFeeling() throws {
        let burdock = try #require(master.foods.first { $0.name == "ごぼう" })
        let request = gutPostRequest(
            meals: [
                MealRecord(eatenDateTime: startOfToday.addingTimeInterval(3_600), foodID: burdock.id, grams: 100),
                MealRecord(eatenDateTime: startOfToday.addingTimeInterval(-3_600), foodID: burdock.id, grams: 50),
            ],
            walks: [WalkRecord(walkedDateTime: startOfToday.addingTimeInterval(7_200), minutes: 30), WalkRecord(walkedDateTime: startOfToday.addingTimeInterval(-60), minutes: 99)],
            stools: [StoolRecord(passedDateTime: startOfToday.addingTimeInterval(10 * 3_600), form: .hard)],
            interval: todayInterval, master: master, tuning: try loadBundledJSON(type: Tuning.self, resource: "Tuning"))
        let json = try #require(String(data: JSONEncoder().encode(request), encoding: .utf8))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["meals", "walkMinutes", "stool"])
        #expect(Set(try #require(object["stool"] as? [String: Any]).keys) == ["departedCount"])
        #expect(!json.contains("hard"))
        #expect(!json.contains("form"))
        #expect(!json.contains("feeling"))
        #expect(request.meals == [GutPostRequest.Meal(foodName: "ごぼう", grams: 100)])
        #expect(request.walkMinutes == 30)
    }

    /// お通じの無い日は stool を null で送り、量の無い食べたものは grams を null で送る。
    @Test func gutPostRequestSendsNullForNoStoolAndNoGrams() throws {
        let json = try #require(
            String(
                data: JSONEncoder().encode(
                    gutPostRequest(
                        meals: [MealRecord(eatenDateTime: startOfToday, foodID: try #require(master.foods.first { $0.name == "ごぼう" }).id, grams: nil)],
                        walks: [], stools: [], interval: todayInterval, master: master, tuning: try loadBundledJSON(type: Tuning.self, resource: "Tuning"))),
                encoding: .utf8))
        #expect(json.contains(#""stool":null"#))
        #expect(json.contains(#""grams":null"#))
    }

    // MARK: - AI の投稿の受け取り

    /// 記録が変わっていない (同じ日に同じ依頼) 時は、開き直してもサーバーを呼ばずに前の投稿を出す。
    @Test func sameRequestOnTheSameDayDoesNotCallServerAgain() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let source = source(server: server, cache: temporaryCache())
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        #expect(try await source.posts(request: request).map(\.text) == ["AI 1"])
        server.gutPostAnswer = .posts([post(text: "AI 2")])
        #expect(try await source.posts(request: request).map(\.text) == ["AI 1"])
        #expect(server.receivedRequests.count == 1)
    }

    /// 記録が変わった時はサーバーを呼び直し、新しい投稿を出す。
    @Test func changedRequestCallsServerAgain() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let source = source(server: server, cache: temporaryCache())
        _ = try await source.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil))
        server.gutPostAnswer = .posts([post(text: "AI 2")])
        #expect(try await source.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil)).map(\.text) == ["AI 2"])
        #expect(server.receivedRequests.count == 2)
    }

    /// 前の日に受け取った投稿は使わず、サーバーを呼ぶ。
    @Test func previousDayCacheIsNotUsed() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let cache = temporaryCache()
        cache.write(received: ReceivedGutPosts(receivedDate: startOfToday.addingTimeInterval(-24 * 60 * 60), request: request, posts: [post(text: "昨日")]))
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "今日")]))
        #expect(try await source(server: server, cache: cache).posts(request: request).map(\.text) == ["今日"])
        #expect(server.receivedRequests.count == 1)
    }

    /// 上限に達した答えと通信の失敗の時は、その日に最後に受け取った投稿を出す。
    @Test func limitReachedOrFailureShowsTodaysLastPosts() async throws {
        for answer in [GutPostAnswer.limitReached, nil] {
            let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "前の投稿")]))
            let source = source(server: server, cache: temporaryCache())
            _ = try await source.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil))
            server.gutPostAnswer = answer
            #expect(try await source.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil)).map(\.text) == ["前の投稿"])
        }
    }

    /// 上限に達した答え・通信の失敗・サーバーが無い時で、その日に受け取った投稿が無ければ、同梱の見本を出す。
    @Test func limitReachedOrFailureWithoutTodaysPostsShowsSamples() async throws {
        let sampleIDs = Set(samplePosts.map(\.id))
        for server in [CountingKingramServer(gutPostAnswer: .limitReached), CountingKingramServer(gutPostAnswer: nil), nil] {
            let posts = try await source(server: server, cache: temporaryCache()).posts(request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil))
            #expect(posts.count == 3)
            #expect(Set(posts.map(\.id)).isSubset(of: sampleIDs))
        }
    }

    // MARK: - 写真

    /// 大きい写真は長辺 1092px に縮め、小さい写真は大きくしない。
    @Test func mealPhotoIsShrunkToTheLongEdge() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let shrunk = try #require(
            UIImage(data: try #require(mealPhotoJPEGData(image: UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: format).image { _ in }))))
        #expect(shrunk.size.width * shrunk.scale == 1092)
        #expect(shrunk.size.height * shrunk.scale == 819)
        let kept = try #require(
            UIImage(data: try #require(mealPhotoJPEGData(image: UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400), format: format).image { _ in }))))
        #expect(kept.size.width * kept.scale == 600)
    }

    // MARK: - 招待のリンク

    /// 招待のリンクから、作った時のフォローの ID を取り出せる。ほかの URL からは取り出さない。
    @Test func invitationURLRoundTrips() throws {
        let url = try #require(followInvitationURL(followCode: "ABCD2345"))
        #expect(url.absoluteString == "kingram://follow?code=ABCD2345")
        #expect(followCode(invitationURL: url) == "ABCD2345")
        #expect(followCode(invitationURL: try #require(URL(string: "kingram://other?code=ABCD2345"))) == nil)
        #expect(followCode(invitationURL: try #require(URL(string: "https://follow?code=ABCD2345"))) == nil)
    }

    // MARK: - メンテナンス中

    /// 形の正しい状態を読み、message と button の形が違う時はその項目だけを捨てる。
    @Test func parsesMaintenanceState() throws {
        #expect(
            parseMaintenanceState(
                data: Data(
                    #"{"maintenance":true,"message":"止めています","button":{"label":"詳しく","url":"https://example.com"},"source":"cost","changedAt":"2026-12-05T00:00:00Z"}"#.utf8))
                == MaintenanceState(maintenance: true, message: "止めています", button: .init(label: "詳しく", url: try #require(URL(string: "https://example.com")))))
        #expect(
            parseMaintenanceState(
                data: Data(#"{"maintenance":true,"message":"","button":{"label":"詳しく","url":"ftp://example.com"},"source":"owner","changedAt":"x"}"#.utf8))
                == MaintenanceState(maintenance: true, message: nil, button: nil))
    }

    /// maintenance・source・changedAt の形が違う状態は読まない (メンテナンス中でないとして扱う)。
    @Test func rejectsMalformedMaintenanceState() {
        for json in [
            #"{"maintenance":"true","source":"owner","changedAt":"x"}"#,
            #"{"maintenance":true,"source":"someone","changedAt":"x"}"#,
            #"{"maintenance":true,"source":"owner"}"#,
            #"not json"#,
        ] {
            #expect(parseMaintenanceState(data: Data(json.utf8)) == nil, "\(json)")
        }
    }

    // MARK: - お通じの知らせ

    /// まだ出していない知らせを 1 回だけ出し、同じ知らせは閉じた後にもう一度受け取っても出さない。
    @Test func stoolNoticeIsPresentedOnlyOnce() {
        let center = StoolNoticeCenter(userDefaults: nil)
        let notice = FollowingFeed.StoolNotice(id: "n1", departedCount: 3, noticedDateTime: startOfToday)
        center.present(notices: [notice])
        #expect(center.presentedNotice == notice)
        center.dismiss()
        center.present(notices: [notice])
        #expect(center.presentedNotice == nil)
        let newNotice = FollowingFeed.StoolNotice(id: "n2", departedCount: 1, noticedDateTime: startOfToday)
        center.present(notices: [newNotice, notice])
        #expect(center.presentedNotice == newNotice)
    }

    /// 出した知らせの ID は UserDefaults に書き、作り直しても (アプリを開き直しても) 同じ知らせを出さない。
    @Test func shownStoolNoticeIDsSurviveRelaunch() throws {
        let suiteName = "ServerFeatureTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let notice = FollowingFeed.StoolNotice(id: "n1", departedCount: 3, noticedDateTime: startOfToday)
        StoolNoticeCenter(userDefaults: userDefaults).present(notices: [notice])
        let relaunched = StoolNoticeCenter(userDefaults: userDefaults)
        relaunched.present(notices: [notice])
        #expect(relaunched.presentedNotice == nil)
    }
}
