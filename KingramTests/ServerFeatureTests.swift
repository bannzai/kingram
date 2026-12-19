import Foundation
import Testing

@testable import Kingram

/// 投稿の生成と自分の腸の公開の状態の答えを決めておき、投稿の生成の依頼と送られた公開の投稿・うんちの知らせと、フォロー中の受け取りの回数を覚える `KingramServer`。
/// 投稿の生成・公開の状態の読み出し・公開の投稿の送信・うんちの知らせ・フォロー中の受け取り以外の操作は使わない。
final class CountingKingramServer: KingramServer {
    /// 投稿の生成の答え。nil の時は通信に失敗する
    var gutPostAnswer: GutPostAnswer?
    /// 投稿の生成が呼ばれた時の依頼 (呼ばれた順)
    private(set) var receivedRequests: [GutPostRequest] = []
    /// 投稿の生成が呼ばれた時の、その日に既に作ってもらった回数 (呼ばれた順)
    private(set) var receivedPreviousGenerationCounts: [Int] = []

    /// 通信の失敗
    struct Failure: Error {}

    /// `gutPostAnswer` の答えで作る。class には memberwise init が無いため書く (呼ばれた回数を数えるため class にしている)
    init(gutPostAnswer: GutPostAnswer?) {
        self.gutPostAnswer = gutPostAnswer
    }

    /// 投稿の生成の答えを返す前に呼ぶ処理 (受け取りの途中に起きる操作を作るため)
    var onGenerate: (() -> Void)?

    /// 依頼を覚えて、`onGenerate` を呼んでから、決めておいた答えを返すか失敗する
    func generateGutPosts(request: GutPostRequest, previousGenerationCount: Int) async throws -> GutPostAnswer {
        receivedRequests.append(request)
        receivedPreviousGenerationCounts.append(previousGenerationCount)
        onGenerate?()
        guard let gutPostAnswer else { throw Failure() }
        return gutPostAnswer
    }

    /// 自分の腸の公開の状態の答え。nil の時は通信に失敗する (公開の投稿を送らないテストでは呼ばれても送らないだけのため、nil から始める)
    var myPublicGut: MyPublicGut?
    /// 公開の投稿として送られた投稿 (送られた回ごと、送られた順)
    private(set) var submittedPosts: [[GutPostDraft]] = []

    /// 公開の状態を答える前に呼ぶ (答えを待つ間に利用者が公開した時を作るため)
    var onFetchingMyPublicGut: () -> Void = {}

    /// 公開の状態の読み出しが呼ばれた回数
    private(set) var fetchMyPublicGutCount = 0

    /// 呼ばれた回数を数え、`onFetchingMyPublicGut` を呼んでから、決めておいた公開の状態を返すか失敗する
    func fetchMyPublicGut() async throws -> MyPublicGut {
        fetchMyPublicGutCount += 1
        onFetchingMyPublicGut()
        guard let myPublicGut else { throw Failure() }
        return myPublicGut
    }

    /// true の時は、公開の投稿の送信を覚えた後に失敗させる (送れなかった時を作るため)
    var failsSubmittingGutPosts = false

    /// 公開の投稿を受け取った後に呼ぶ (送るのを待つ間に日が変わった時を作るため)
    var onSubmittingGutPosts: () -> Void = {}

    /// 送られた投稿を覚えて `onSubmittingGutPosts` を呼び、その数を返す。`failsSubmittingGutPosts` の時は覚えた後に失敗する
    func submitGutPosts(posts: [GutPostDraft]) async throws -> Int {
        submittedPosts.append(posts)
        onSubmittingGutPosts()
        guard !failsSubmittingGutPosts else { throw Failure() }
        return posts.count
    }
    /// 使わない
    func publishGut() async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func changeFollowCode(followCode: String) async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func unpublishGut() async throws { throw Failure() }
    /// うんちの知らせとして送られた旅立った菌の数と形 (送られた順)
    private(set) var noticedStools: [(departedCount: Int, form: StoolForm?)] = []
    /// 送られた知らせを覚える
    func noticeStool(departedCount: Int, form: StoolForm?) async throws {
        noticedStools.append((departedCount, form))
    }
    /// 使わない
    func followGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func unfollowGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func blockGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func reportGut(followCode: String, postID: String) async throws { throw Failure() }
    /// フォロー中の投稿と知らせの受け取りが呼ばれた回数
    private(set) var fetchFollowingFeedCount = 0
    /// 呼ばれた回数を数えて失敗する (投稿を読む関数を呼ばないことを確かめるテストで、呼ばれた回数だけを見る)
    func fetchFollowingFeed() async throws -> FollowingFeed {
        fetchFollowingFeedCount += 1
        throw Failure()
    }
    /// 知らせだけの受け取りの答え。nil の時は通信に失敗する
    var followingStoolNotices: FollowingStoolNotices?
    /// 知らせだけの受け取りが呼ばれた回数
    private(set) var fetchFollowingStoolNoticesCount = 0
    /// 呼ばれた回数を数えて、決めておいた答えを返すか失敗する
    func fetchFollowingStoolNotices() async throws -> FollowingStoolNotices {
        fetchFollowingStoolNoticesCount += 1
        guard let followingStoolNotices else { throw Failure() }
        return followingStoolNotices
    }
    /// 使わない
    func deleteMyData() async throws { throw Failure() }
}

/// フォロー中の受け取りを呼ばれた順に止め、テストが `finish(callIndex:result:)` で結果を渡すまで返さない `KingramServer`。受け取りの完了の順を始めた順と逆にするために使う。
final class GatedFollowingFeedServer: KingramServer {
    /// 呼ばれた順の、止まっている受け取り
    private(set) var waitingCalls: [CheckedContinuation<FollowingFeed, any Error>] = []

    /// 通信の失敗
    struct Failure: Error {}

    /// 止まって、テストが渡す結果を返すか投げる
    func fetchFollowingFeed() async throws -> FollowingFeed {
        try await withCheckedThrowingContinuation { continuation in waitingCalls.append(continuation) }
    }

    /// `callIndex` 番目 (0 始まり) に呼ばれた受け取りに `result` を渡して再開させる
    func finish(callIndex: Int, result: Result<FollowingFeed, Failure>) {
        waitingCalls[callIndex].resume(with: result.mapError { $0 as any Error })
    }

    /// 使わない
    func generateGutPosts(request: GutPostRequest, previousGenerationCount: Int) async throws -> GutPostAnswer { throw Failure() }
    /// 使わない
    func submitGutPosts(posts: [GutPostDraft]) async throws -> Int { throw Failure() }
    /// 使わない
    func fetchMyPublicGut() async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func publishGut() async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func changeFollowCode(followCode: String) async throws -> MyPublicGut { throw Failure() }
    /// 使わない
    func unpublishGut() async throws { throw Failure() }
    /// 使わない
    func noticeStool(departedCount: Int, form: StoolForm?) async throws { throw Failure() }
    /// 使わない
    func followGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func unfollowGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func blockGut(followCode: String) async throws { throw Failure() }
    /// 使わない
    func reportGut(followCode: String, postID: String) async throws { throw Failure() }
    /// フォロー中の受け取りと同じく止まり、渡された結果から投稿を除いて返す (知らせだけの受け取りの完了の順も、フォロー中の受け取りと同じ順で作るため)
    func fetchFollowingStoolNotices() async throws -> FollowingStoolNotices {
        let feed = try await fetchFollowingFeed()
        return FollowingStoolNotices(followCodes: feed.followCodes, stoolNotices: feed.stoolNotices)
    }
    /// 使わない
    func deleteMyData() async throws { throw Failure() }
}

/// サーバーを使う機能 (開発者メニューで選ぶ Claude の道の投稿・招待のリンク・メンテナンス中・うんちの知らせ) の、端末の側の計算のテスト。
/// 投稿の受け取りのテストは、その日の投稿への足し方・上限・日の変わり目を、サーバーに作ってもらう道 (`ServerGutPostGenerator`) で確かめる (Private Cloud Compute の道と同じ `DailyGutPostSource` を通るため)。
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

    /// 同梱のデータの、名前が `name` の食材。無ければ失敗にする
    func food(name: String) throws -> Food {
        try #require(master.foods.first { $0.name == name })
    }

    /// 本文が `text` の投稿 1 件
    func post(text: String) -> GutPost {
        GutPost(id: UUID(), author: GutPostAuthor(name: "ビフィズス菌", handle: "bifido", bacteriumID: nil), text: text, postedDateTime: startOfToday)
    }

    /// 毎回別のファイルに置く投稿の置き場所 (テストどうしで持ち越さないため)
    func temporaryCache() -> GutPostCache {
        GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "ServerFeatureTests-\(UUID().uuidString).json"))
    }

    /// `server` に作ってもらう `DailyGutPostSource`。今の時刻は今日の正午
    func source(server: CountingKingramServer?, cache: GutPostCache) -> DailyGutPostSource {
        DailyGutPostSource(
            generator: server.map { ServerGutPostGenerator(server: $0) }, server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: cache, isSendingAllowed: { _ in true },
            now: { [startOfToday] in startOfToday.addingTimeInterval(12 * 60 * 60) })
    }

    // MARK: - AI に送る依頼

    /// Functions に送る内容に、うんちの形と実感が入らない。送るのはその日の食べたもの (名前と量)・歩いた分数・旅立った菌の数だけ。
    @Test func gutPostRequestDoesNotContainStoolFormOrFeeling() throws {
        let burdock = try food(name: "ごぼう")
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

    /// 食べたものは Functions の上限の件数 (30 件) ちょうどまではすべて送り、上限を超えた分は食べた順の後ろを送らない。
    /// 歩いた分数の合計は 1 日の分数 (1440 分) ちょうどまではそのまま送り、超えた時は 1440 分にする。
    @Test func gutPostRequestStaysWithinServerLimits() throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        let burdock = try food(name: "ごぼう")
        let meals = (0...gutPostRequestMealsLimit).map { index in
            MealRecord(eatenDateTime: startOfToday.addingTimeInterval(Double(index) * 60), foodID: burdock.id, grams: Double(index + 1))
        }
        let atLimit = gutPostRequest(
            meals: Array(meals.prefix(gutPostRequestMealsLimit)), walks: [WalkRecord(walkedDateTime: startOfToday, minutes: 720), WalkRecord(walkedDateTime: startOfToday, minutes: 720)],
            stools: [], interval: todayInterval, master: master, tuning: tuning)
        #expect(atLimit.meals.count == 30)
        #expect(atLimit.walkMinutes == 1440)
        let overLimit = gutPostRequest(
            meals: meals, walks: [WalkRecord(walkedDateTime: startOfToday, minutes: 800), WalkRecord(walkedDateTime: startOfToday, minutes: 800)],
            stools: [], interval: todayInterval, master: master, tuning: tuning)
        #expect(overLimit.meals.count == 30)
        #expect(overLimit.meals.last?.grams == 30)
        #expect(overLimit.walkMinutes == 1440)
    }

    /// うんちの無い日は stool を null で送り、量の無い食べたものは grams を null で送る。
    @Test func gutPostRequestSendsNullForNoStoolAndNoGrams() throws {
        let json = try #require(
            String(
                data: JSONEncoder().encode(
                    gutPostRequest(
                        meals: [MealRecord(eatenDateTime: startOfToday, foodID: try food(name: "ごぼう").id, grams: nil)],
                        walks: [], stools: [], interval: todayInterval, master: master, tuning: try loadBundledJSON(type: Tuning.self, resource: "Tuning"))),
                encoding: .utf8))
        #expect(json.contains(#""stool":null"#))
        #expect(json.contains(#""grams":null"#))
    }

    // MARK: - AI の投稿の受け取り

    /// 記録が変わっていない (同じ日に同じ依頼) 時は、開き直してもサーバーを呼ばずに前の投稿を出す。
    @Test func sameRequestOnTheSameDayDoesNotCallServerAgain() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        #expect(try await gutPostSource.posts(request: request, isPulled: false).map(\.text) == ["AI 1"])
        server.gutPostAnswer = .posts([post(text: "AI 2")])
        #expect(try await gutPostSource.posts(request: request, isPulled: false).map(\.text) == ["AI 1"])
        #expect(server.receivedRequests.count == 1)
    }

    /// 記録が変わった時は画面を開いただけでもサーバーを呼び直し、新しい投稿を、その日に受け取った投稿の前に足して出す。
    @Test func changedRequestCallsServerAgain() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        _ = try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false)
        server.gutPostAnswer = .posts([post(text: "AI 2")])
        #expect(try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil), isPulled: false).map(\.text) == ["AI 2", "AI 1"])
        #expect(server.receivedRequests.count == 2)
        // 変わった後の記録のまま開き直しても、サーバーを呼ばない
        #expect(try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil), isPulled: false).map(\.text) == ["AI 2", "AI 1"])
        #expect(server.receivedRequests.count == 2)
    }

    /// `generateGutPosts` に送る内容は、記録の項目と、その日に既に作ってもらった回数を同じ階層に並べたもの (Functions が `request` の項目を直下から読むため)。
    @Test func gutPostGenerationMessageKeepsRequestKeysAtTopLevel() throws {
        let object = try #require(
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(
                    FirebaseKingramServer.GutPostGenerationMessage(
                        request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), previousGenerationCount: 2))) as? [String: Any])
        #expect(Set(object.keys) == ["meals", "walkMinutes", "stool", "previousGenerationCount"])
        #expect(object["previousGenerationCount"] as? Int == 2)
        #expect(object["walkMinutes"] as? Int == 10)
    }

    /// 受け取った回数の無いファイル (TestFlight の 1.0 (9) が書いた形) でも、その日の投稿を出し、引っ張ると残したまま足す。既に 1 回作ってもらったものとしてサーバーに伝える。
    @Test func cacheWrittenWithoutReceivedCountKeepsPosts() async throws {
        let cache = temporaryCache()
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        _ = cache.add(posts: [post(text: "前の版")], request: request, receivedDate: startOfToday, receiving: cache.beginReceiving())
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: cache.fileURL)) as? [String: Any])
        #expect(object.removeValue(forKey: "receivedCount") as? Int == 1)
        try JSONSerialization.data(withJSONObject: object).write(to: cache.fileURL)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "新しい版")]))
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: false).map(\.text) == ["前の版"])
        #expect(server.receivedRequests.isEmpty)
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: true).map(\.text) == ["新しい版", "前の版"])
        #expect(server.receivedPreviousGenerationCounts == [1])
    }

    /// 前の日の投稿が残っている置き場所に今日の投稿を足すと、今日の投稿だけになり、回数も 1 から数え直す。
    @Test func addingTodaysPostsDropsPreviousDayPosts() {
        let cache = temporaryCache()
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        _ = cache.add(
            posts: [post(text: "昨日")], request: request, receivedDate: startOfToday.addingTimeInterval(-24 * 60 * 60), receiving: cache.beginReceiving())
        #expect(
            cache.add(posts: [post(text: "今日")], request: request, receivedDate: startOfToday, receiving: cache.beginReceiving()).map(\.text) == ["今日"])
        #expect(cache.read()?.receivedCount == 1)
    }

    /// 引っ張って更新した答えの投稿が 0 件 (Functions が全部捨てた時) でも、前の投稿は残る。次に引いた時は、その回も作ってもらった回数に数えて伝える。
    @Test func pullingWithEmptyAnswerKeepsPosts() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        server.gutPostAnswer = .posts([])
        for _ in 1...2 {
            #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI 1"])
        }
        #expect(server.receivedPreviousGenerationCounts == [0, 1, 2])
    }

    /// その日の最初の答えが投稿 0 件だった後に引くと、受け取った投稿だけが並ぶ (前の投稿が無い時も足せる)。
    @Test func pullingAfterEmptyFirstAnswerShowsNewPosts() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        #expect(try await gutPostSource.posts(request: request, isPulled: false).isEmpty)
        server.gutPostAnswer = .posts([post(text: "AI 1")])
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI 1"])
        #expect(server.receivedPreviousGenerationCounts == [0, 1])
    }

    /// 前の日に受け取った投稿は使わず、サーバーを呼ぶ。
    @Test func previousDayCacheIsNotUsed() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let cache = temporaryCache()
        _ = cache.add(
            posts: [post(text: "昨日")], request: request, receivedDate: startOfToday.addingTimeInterval(-24 * 60 * 60), receiving: cache.beginReceiving())
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "今日")]))
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: false).map(\.text) == ["今日"])
        #expect(server.receivedRequests.count == 1)
        #expect(cache.read()?.receivedDate == startOfToday)
    }

    /// 前の日に受け取った投稿は、読んだ時に置き場所から消す。今日の受け取りに失敗しても、前の日の投稿は残さず見本を出す。
    @Test func previousDayCacheIsRemovedWhenRead() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let cache = temporaryCache()
        _ = cache.add(
            posts: [post(text: "昨日")], request: request, receivedDate: startOfToday.addingTimeInterval(-24 * 60 * 60), receiving: cache.beginReceiving())
        #expect(
            Set(try await source(server: CountingKingramServer(gutPostAnswer: nil), cache: cache).posts(request: request, isPulled: false).map(\.id))
                .isSubset(of: Set(samplePosts.map(\.id))))
        #expect(cache.read() == nil)
    }

    /// 受け取りの途中で日が変わり、受け取りに失敗した時は、前の日に受け取った投稿を出さず見本を出す。
    @Test func dayChangeDuringReceivingDoesNotShowPreviousDayPosts() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "前の日")]))
        // 前の日の正午から今日の正午へ進める (端末の時間帯が UTC から 12 時間以内なら、どちらも 1 日の中ほどになるため)
        var now = startOfToday.addingTimeInterval(-12 * 60 * 60)
        let gutPostSource = DailyGutPostSource(
            generator: ServerGutPostGenerator(server: server), server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: temporaryCache(), isSendingAllowed: { _ in true }, now: { now })
        _ = try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false)
        server.gutPostAnswer = nil
        server.onGenerate = { [startOfToday] in now = startOfToday.addingTimeInterval(12 * 60 * 60) }
        let posts = try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil), isPulled: false)
        #expect(!posts.map(\.text).contains("前の日"))
        #expect(Set(posts.map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
    }

    /// 受け取りの途中で日が変わった時は、受け取れても、その投稿 (前の日の記録への投稿) を書かず出さず、見本を出す。
    @Test func dayChangeDuringSuccessfulReceivingDoesNotKeepPosts() async throws {
        let cache = temporaryCache()
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "前の日の記録への投稿")]))
        // 前の日の正午から今日の正午へ進める (端末の時間帯が UTC から 12 時間以内なら、どちらも 1 日の中ほどになるため)
        var now = startOfToday.addingTimeInterval(-12 * 60 * 60)
        server.onGenerate = { [startOfToday] in now = startOfToday.addingTimeInterval(12 * 60 * 60) }
        #expect(
            Set(
                try await DailyGutPostSource(
                    generator: ServerGutPostGenerator(server: server), server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: cache, isSendingAllowed: { _ in true }, now: { now }
                ).posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false).map(\.id)
            ).isSubset(of: Set(samplePosts.map(\.id))))
        #expect(cache.read() == nil)
    }

    /// 同じ依頼の受け取りが重なり、後から始めた受け取りが失敗した時は、先に始めた受け取りの答えを書く (受け取れた投稿を捨てない)。
    @Test func earlierResponseIsKeptWhenLaterReceivingFails() async throws {
        let cache = temporaryCache()
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "先に始めた")]))
        // 先に始めた受け取りの途中で、後から始めた受け取りが始まり、答えを書かずに失敗した
        server.onGenerate = { _ = cache.beginReceiving() }
        _ = try await source(server: server, cache: cache).posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false)
        #expect(cache.read()?.posts.map(\.text) == ["先に始めた"])
    }

    /// 受け取りの途中に置き場所が捨てられた (腸の公開の状態が変わった) 時は、その答えを書き戻さず、次の受け取りでサーバーを呼び直す。
    @Test func clearedCacheIsNotRestoredByInFlightResponse() async throws {
        let cache = temporaryCache()
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "公開する前")]))
        server.onGenerate = { cache.clear() }
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: false).map(\.text) == ["公開する前"])
        #expect(cache.read() == nil)
        server.onGenerate = nil
        server.gutPostAnswer = .posts([post(text: "公開した後")])
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: false).map(\.text) == ["公開した後"])
        #expect(server.receivedRequests.count == 2)
    }

    /// 受け取りの途中に置き場所が捨てられ、その後に始めた受け取りが先に答えを書いた時は、捨てる前に始めた受け取りも、捨てた後の投稿だけを返す (画面に公開する前の投稿を戻さないため)。
    @Test func inFlightResponseAfterClearReturnsPostsReceivedAfterClear() async throws {
        let cache = temporaryCache()
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "公開する前")]))
        server.onGenerate = {
            cache.clear()
            _ = cache.add(posts: [post(text: "公開した後")], request: request, receivedDate: startOfToday, receiving: cache.beginReceiving())
        }
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: true).map(\.text) == ["公開した後"])
        #expect(cache.read()?.posts.map(\.text) == ["公開した後"])
    }

    /// 受け取りが重なり、後から始めた受け取りの答えを書いた後に、先に始めた受け取りの答えが返っても、後の答えの投稿と依頼を残したまま投稿だけを足す。
    @Test func earlierResponseKeepsLaterResponse() async throws {
        let cache = temporaryCache()
        let laterRequest = GutPostRequest(meals: [], walkMinutes: 20, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "先に始めた")]))
        server.onGenerate = {
            // 先に始めた受け取りの途中で、後から始めた受け取りが答えを書いた
            _ = cache.add(posts: [post(text: "後から始めた")], request: laterRequest, receivedDate: startOfToday, receiving: cache.beginReceiving())
        }
        let gutPostSource = source(server: server, cache: cache)
        // 両方の投稿を返し、画面が先に始めた受け取りの結果を捨てない (GutSNSTimeline が returnsAllPostsOfDay で決める)
        #expect(gutPostSource.returnsAllPostsOfDay)
        #expect(
            try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false).map(\.text) == ["先に始めた", "後から始めた"])
        #expect(cache.read()?.posts.map(\.text) == ["先に始めた", "後から始めた"])
        #expect(cache.read()?.request == laterRequest)
    }

    /// 記録を変えずに引っ張って更新すると、サーバーを呼び、前の投稿を残したまま新しい投稿を上に足す。サーバーにはその日に既に受け取った回数を伝える。
    /// 足した投稿は、画面を開き直しても (別の `DailyGutPostSource` でも) サーバーを呼ばずに出る。
    @Test func pullingAddsPostsAndKeepsThemAfterReopening() async throws {
        let cache = temporaryCache()
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        _ = try await source(server: server, cache: cache).posts(request: request, isPulled: false)
        for (text, expected) in [("AI 2", ["AI 2", "AI 1"]), ("AI 3", ["AI 3", "AI 2", "AI 1"])] {
            server.gutPostAnswer = .posts([post(text: text)])
            #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: true).map(\.text) == expected)
        }
        #expect(server.receivedPreviousGenerationCounts == [0, 1, 2])
        #expect(try await source(server: server, cache: cache).posts(request: request, isPulled: false).map(\.text) == ["AI 3", "AI 2", "AI 1"])
        #expect(server.receivedRequests.count == 3)
    }

    /// 引っ張って更新した時に、上限に達した答えか通信の失敗なら、投稿は増えも減りもせず、失敗にもならない。
    @Test func pullingWhenLimitReachedOrFailingKeepsPosts() async throws {
        for answer in [GutPostAnswer.limitReached, nil] {
            let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1"), post(text: "AI 2")]))
            let gutPostSource = source(server: server, cache: temporaryCache())
            let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
            let posts = try await gutPostSource.posts(request: request, isPulled: false)
            server.gutPostAnswer = answer
            #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.id) == posts.map(\.id))
            #expect(server.receivedRequests.count == 2)
        }
    }

    /// 1 分の間に引っ張って更新できるのは 10 回まで (owner の決定。issue #147)。11 回目はサーバーを呼ばず、投稿は増えも減りもせず、失敗にもならない。最初の回から 60 秒たつと、また足せる。
    @Test func pullingMoreThanTenTimesInOneMinuteDoesNotCallServer() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 0")]))
        var gutPostSource = source(server: server, cache: temporaryCache())
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        let firstPulledDateTime = startOfToday.addingTimeInterval(12 * 60 * 60)
        for number in 1...10 {
            gutPostSource.now = { firstPulledDateTime.addingTimeInterval(TimeInterval(number - 1)) }
            server.gutPostAnswer = .posts([post(text: "AI \(number)")])
            #expect(try await gutPostSource.posts(request: request, isPulled: true).count == number + 1)
        }
        server.gutPostAnswer = .posts([post(text: "AI 11")])
        let tenPulledTexts = (0...10).reversed().map { "AI \($0)" }
        // 断った回は数えないため、59.9 秒に断られた直後の 60 秒には始められる
        for seconds in [10, 59.9] {
            gutPostSource.now = { firstPulledDateTime.addingTimeInterval(seconds) }
            #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == tenPulledTexts)
        }
        #expect(server.receivedRequests.count == 11)
        gutPostSource.now = { firstPulledDateTime.addingTimeInterval(60) }
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI 11"] + tenPulledTexts)
        #expect(server.receivedRequests.count == 12)
    }

    /// 引きすぎてサーバーを呼ばない間も、記録が変わってから画面を開いた時はサーバーを呼ぶ。引きすぎた回の依頼は、受け取ったものとして覚えない。
    @Test func openingWithChangedRequestCallsServerWhilePullIsLimited() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1")]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        for _ in 1...10 {
            _ = try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: true)
        }
        server.gutPostAnswer = .posts([post(text: "AI 2")])
        let changedRequest = GutPostRequest(meals: [], walkMinutes: 20, stool: nil)
        #expect(try await gutPostSource.posts(request: changedRequest, isPulled: true).map(\.text) == ["AI 1"])
        #expect(try await gutPostSource.posts(request: changedRequest, isPulled: false).map(\.text) == ["AI 2", "AI 1"])
        #expect(server.receivedRequests.count == 11)
    }

    /// その日の投稿をまだ受け取れていない時に引きすぎると、サーバーを呼ばずに同梱の見本を出す。
    @Test func pullingTooOftenWithoutReceivedPostsShowsSamples() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        let gutPostSource = source(server: server, cache: temporaryCache())
        for _ in 1...11 {
            #expect(try await !gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: true).isEmpty)
        }
        #expect(server.receivedRequests.count == 10)
    }

    /// 端末の時計が戻された時は、戻す前に引いた回を数えず、サーバーを呼べる。
    @Test func pullsRecordedAfterCurrentTimeAreNotCounted() {
        let cache = temporaryCache()
        for _ in 1...10 {
            #expect(cache.reservePull(dateTime: startOfToday.addingTimeInterval(60 * 60)))
        }
        #expect(!cache.reservePull(dateTime: startOfToday.addingTimeInterval(60 * 60)))
        #expect(cache.reservePull(dateTime: startOfToday))
    }

    /// 既にある投稿と同じ本文の投稿は足さない。足す投稿の時刻は、既にある一番前の投稿より古くならない。
    @Test func addedPostsAreNotDuplicatedAndNotOlderThanExistingPosts() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        var firstPost = post(text: "AI 1")
        firstPost.postedDateTime = startOfToday.addingTimeInterval(600)
        let server = CountingKingramServer(gutPostAnswer: .posts([firstPost]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        var newerPost = post(text: "AI 2")
        newerPost.postedDateTime = startOfToday.addingTimeInterval(660)
        // post(text:) の時刻は今日の 0 時で、firstPost より古い
        server.gutPostAnswer = .posts([newerPost, post(text: "AI 3"), post(text: "AI 1")])
        let posts = try await gutPostSource.posts(request: request, isPulled: true)
        #expect(posts.map(\.text) == ["AI 2", "AI 3", "AI 1"])
        #expect(posts.map(\.postedDateTime) == [660, 600, 600].map { startOfToday.addingTimeInterval($0) })
    }

    /// 1 回の答えの中に同じ本文の投稿が重なっていても、最初の 1 件だけを足す。その日の最初の受け取りでも、引っ張って足す時でも同じ。
    @Test func samePostsInOneAnswerAreAddedOnce() async throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1"), post(text: "AI 1"), post(text: "AI 2")]))
        let gutPostSource = source(server: server, cache: temporaryCache())
        #expect(try await gutPostSource.posts(request: request, isPulled: false).map(\.text) == ["AI 1", "AI 2"])
        server.gutPostAnswer = .posts([post(text: "AI 3"), post(text: "AI 4"), post(text: "AI 3")])
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI 3", "AI 4", "AI 1", "AI 2"])
    }

    /// 受け取りの途中に置き場所が捨てられ、捨てた後の投稿がまだ無い時も、1 回の答えの中で重なった同じ本文は 1 件だけ返す。
    @Test func samePostsInAnswerDiscardedWhileReceivingAreReturnedOnce() async throws {
        let cache = temporaryCache()
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI 1"), post(text: "AI 1"), post(text: "AI 2")]))
        server.onGenerate = { cache.clear() }
        #expect(
            try await source(server: server, cache: cache).posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: true).map(\.text)
                == ["AI 1", "AI 2"])
        #expect(cache.read() == nil)
    }

    /// 上限に達した答えと通信の失敗の時は、その日に受け取った投稿を出す。
    @Test func limitReachedOrFailureShowsTodaysLastPosts() async throws {
        for answer in [GutPostAnswer.limitReached, nil] {
            let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "前の投稿")]))
            let gutPostSource = source(server: server, cache: temporaryCache())
            _ = try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: false)
            server.gutPostAnswer = answer
            #expect(try await gutPostSource.posts(request: GutPostRequest(meals: [], walkMinutes: 20, stool: nil), isPulled: false).map(\.text) == ["前の投稿"])
        }
    }

    /// 上限に達した答え・通信の失敗・サーバーが無い時で、その日に受け取った投稿が無ければ、同梱の見本を出す。
    @Test func limitReachedOrFailureWithoutTodaysPostsShowsSamples() async throws {
        let sampleIDs = Set(samplePosts.map(\.id))
        for server in [CountingKingramServer(gutPostAnswer: .limitReached), CountingKingramServer(gutPostAnswer: nil), nil] {
            let posts = try await source(server: server, cache: temporaryCache()).posts(request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), isPulled: false)
            #expect(posts.count == 3)
            #expect(Set(posts.map(\.id)).isSubset(of: sampleIDs))
        }
    }

    // MARK: - 匿名ログイン

    /// ログインの途中に別の場所からログインを頼まれても、ログインは 1 回だけで、両方が同じログインの終わりを待つ。
    @Test func overlappingSignInsSignInOnce() async throws {
        var signInCount = 0
        var isSignedIn = false
        var isSignedInChecks = 0
        var isGateOpen = false
        let sharedSignIn = SharedSignIn(
            isSignedIn: {
                isSignedInChecks += 1
                return isSignedIn
            },
            signIn: {
                signInCount += 1
                while !isGateOpen { await Task.yield() }
                isSignedIn = true
            })
        let first = Task { try await sharedSignIn.signInIfNeeded() }
        let second = Task { try await sharedSignIn.signInIfNeeded() }
        // 2 つの呼び出しが、どちらもログインしていないと確かめるまで (ログインの途中に重なるまで) 待つ
        while isSignedInChecks < 2 { await Task.yield() }
        isGateOpen = true
        try await first.value
        try await second.value
        #expect(signInCount == 1)
        #expect(isSignedIn)
        try await sharedSignIn.signInIfNeeded()
        #expect(signInCount == 1)
    }

    /// ログインに失敗した時は投げ、次の呼び出しでログインをやり直す (失敗した途中のログインを待たせ続けない)。
    @Test func failedSignInIsRetriedByNextCall() async {
        var signInCount = 0
        let sharedSignIn = SharedSignIn(
            isSignedIn: { false },
            signIn: {
                signInCount += 1
                throw CountingKingramServer.Failure()
            })
        await #expect(throws: CountingKingramServer.Failure.self) { try await sharedSignIn.signInIfNeeded() }
        await #expect(throws: CountingKingramServer.Failure.self) { try await sharedSignIn.signInIfNeeded() }
        #expect(signInCount == 2)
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

    /// 選ぶフォローの ID は、英大文字と数字の 4〜12 文字なら押せる (乱数の ID に使わない 0・O・1・I・L も入る)。
    /// 3 文字・13 文字・記号・小文字・全角の英字・かな・英大文字か数字に結合文字が付いた文字 (キーキャップの 1️⃣・B̈) は押せない (小文字は画面が大文字にそろえてから確かめる)
    @Test(arguments: [
        ("ABCD", true), ("ABCDEFGHJKMN", true), ("OLIVE1", true), ("2026", true), ("ABC", false), ("ABCDEFGHJKMNP", false), ("AB-CD", false), ("abcd", false), ("ＡＢＣＤ", false), ("きんぐらむ", false),
        ("", false), ("1\u{FE0F}\u{20E3}234", false), ("B\u{0308}CDE", false), ("1234", true), ("BCDE", true),
    ])
    func followCodeShape(followCode: String, isShape: Bool) {
        #expect(isFollowCodeShape(followCode: followCode) == isShape)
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

    /// button は label が空でなく url が http か https の時だけ読む。label だけが空の時も捨てる。
    @Test func maintenanceButtonNeedsLabelAndWebURL() throws {
        #expect(parseMaintenanceButton(object: ["label": "", "url": "https://example.com"]) == nil)
        #expect(parseMaintenanceButton(object: ["label": "詳しく", "url": "ftp://example.com"]) == nil)
        #expect(parseMaintenanceButton(object: ["label": "詳しく"]) == nil)
        #expect(parseMaintenanceButton(object: nil) == nil)
        #expect(
            parseMaintenanceButton(object: ["label": "詳しく", "url": "http://example.com"])
                == MaintenanceState.Button(label: "詳しく", url: try #require(URL(string: "http://example.com"))))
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

    // MARK: - うんちの知らせ

    /// まだ出していない知らせを 1 回だけ出し、同じ知らせは閉じた後にもう一度受け取っても出さない。
    @Test func stoolNoticeIsPresentedOnlyOnce() {
        let center = StoolNoticeCenter(userDefaults: nil)
        let notice = FollowingFeed.StoolNotice(id: "n1", departedCount: 3, noticedDateTime: startOfToday)
        center.present(notices: [notice], fetchNumber: center.noticeFetchNumber, now: startOfToday)
        #expect(center.presentedNotice == notice)
        center.dismiss(noticeID: notice.id)
        center.present(notices: [notice], fetchNumber: center.noticeFetchNumber, now: startOfToday)
        #expect(center.presentedNotice == nil)
        let newNotice = FollowingFeed.StoolNotice(id: "n2", departedCount: 1, noticedDateTime: startOfToday)
        center.present(notices: [newNotice, notice], fetchNumber: center.noticeFetchNumber, now: startOfToday)
        #expect(center.presentedNotice == newNotice)
    }

    /// ブロックした (受け取りの番号を進めた) 後は、その前に始めた受け取りの知らせを出さない。ブロックの後に始めた受け取りの知らせは出す。
    @Test func stoolNoticeFetchedBeforeBlockIsNotPresented() {
        let center = StoolNoticeCenter(userDefaults: nil)
        let notice = FollowingFeed.StoolNotice(id: "n1", departedCount: 3, noticedDateTime: startOfToday)
        let fetchNumberBeforeBlock = center.noticeFetchNumber
        center.invalidateNoticeFetches()
        center.present(notices: [notice], fetchNumber: fetchNumberBeforeBlock, now: startOfToday)
        #expect(center.presentedNotice == nil)
        center.present(notices: [notice], fetchNumber: center.noticeFetchNumber, now: startOfToday)
        #expect(center.presentedNotice == notice)
    }

    /// 出した知らせの ID は UserDefaults に書き、作り直しても (アプリを開き直しても) 同じ知らせを出さない。
    @Test func shownStoolNoticeIDsSurviveRelaunch() throws {
        let suiteName = "ServerFeatureTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let notice = FollowingFeed.StoolNotice(id: "n1", departedCount: 3, noticedDateTime: startOfToday)
        let first = StoolNoticeCenter(userDefaults: userDefaults)
        first.present(notices: [notice], fetchNumber: first.noticeFetchNumber, now: startOfToday)
        let relaunched = StoolNoticeCenter(userDefaults: userDefaults)
        relaunched.present(notices: [notice], fetchNumber: relaunched.noticeFetchNumber, now: startOfToday)
        #expect(relaunched.presentedNotice == nil)
    }

    // MARK: - フォロー中の読み込み

    /// 本文が `text` の投稿 1 件と知らせ `noticeIDs` のフォロー中
    func feed(text: String, noticeIDs: [String] = []) -> FollowingFeed {
        FollowingFeed(
            followCodes: ["FRND2345"],
            posts: [FollowingFeed.Post(id: UUID().uuidString, followCode: "FRND2345", authorName: "乳酸菌", authorBacteriumID: "b", text: text, postedDateTime: startOfToday)],
            stoolNotices: noticeIDs.map { FollowingFeed.StoolNotice(id: $0, departedCount: 1, noticedDateTime: startOfToday) })
    }

    /// `server` の `callIndex` 番目の受け取りが止まるまで待つ (Task の中の load が呼ぶまで)
    func waitUntilCalled(server: GatedFollowingFeedServer, callCount: Int) async {
        while server.waitingCalls.count < callCount { await Task.yield() }
    }

    /// 後から始めた受け取り (ブロックの後の読み直し) が先に返った時、先に始めた受け取りの結果で上書きしない。
    @Test func followingTimelineKeepsLatestLoadWhenEarlierLoadReturnsLater() async {
        let server = GatedFollowingFeedServer()
        let timeline = FollowingTimeline()
        let center = StoolNoticeCenter(userDefaults: nil)
        let earlierLoad = Task { await timeline.load(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 1)
        let laterLoad = Task { await timeline.load(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 2)
        server.finish(callIndex: 1, result: .success(feed(text: "ブロックの後")))
        await laterLoad.value
        server.finish(callIndex: 0, result: .success(feed(text: "ブロックの前", noticeIDs: ["old"])))
        await earlierLoad.value
        guard case .loaded(let shown) = timeline.phase else {
            Issue.record("受け取った後の段階になっていない: \(timeline.phase)")
            return
        }
        #expect(shown.posts.map(\.text) == ["ブロックの後"])
        #expect(center.presentedNotice == nil)
    }

    /// アプリが前に出た時の知らせの受け取りの途中でブロックした時は、受け取った知らせを出さない。ブロックしなければ出す。
    @Test func foregroundNoticeFetchDropsNoticesWhenBlockedDuringFetch() async {
        for blocksDuringFetch in [true, false] {
            let server = GatedFollowingFeedServer()
            let center = StoolNoticeCenter(userDefaults: nil)
            let fetch = Task { await presentFollowingStoolNotices(server: server, noticeCenter: center) }
            await waitUntilCalled(server: server, callCount: 1)
            if blocksDuringFetch {
                center.invalidateNoticeFetches()
            }
            server.finish(callIndex: 0, result: .success(feed(text: "投稿", noticeIDs: ["n1"])))
            await fetch.value
            #expect(center.presentedNotice?.id == (blocksDuringFetch ? nil : "n1"), "ブロックした: \(blocksDuringFetch)")
        }
    }

    /// ブロックした時は、受け取ったものからその人の投稿とフォローの ID だけを除き、ほかの人の投稿は残す。受け取っていない時は何もしない。
    @Test func followingTimelineRemovesBlockedGut() async {
        let server = GatedFollowingFeedServer()
        let timeline = FollowingTimeline()
        timeline.removeGut(followCode: "FRND2345")
        #expect(timeline.phase == .loading)
        let load = Task { await timeline.load(server: server, noticeCenter: StoolNoticeCenter(userDefaults: nil)) }
        await waitUntilCalled(server: server, callCount: 1)
        let other = FollowingFeed.Post(id: "other", followCode: "OTHR2345", authorName: "酪酸菌", authorBacteriumID: "b", text: "ほかの人", postedDateTime: startOfToday)
        let loaded = feed(text: "ブロックする人")
        server.finish(
            callIndex: 0,
            result: .success(FollowingFeed(followCodes: loaded.followCodes + ["OTHR2345"], posts: loaded.posts + [other], stoolNotices: [])))
        await load.value
        timeline.removeGut(followCode: "FRND2345")
        #expect(timeline.phase == .loaded(FollowingFeed(followCodes: ["OTHR2345"], posts: [other], stoolNotices: [])))
    }

    /// 受け取りに失敗した時、最初の受け取りなら失敗の表示にし、前に受け取ったものがあればそれを出したままにする。受け取った知らせはまだ出していなければ出す。
    @Test func followingTimelineFailureKeepsLoadedFeed() async {
        let server = GatedFollowingFeedServer()
        let timeline = FollowingTimeline()
        let center = StoolNoticeCenter(userDefaults: nil)
        let firstLoad = Task { await timeline.load(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 1)
        server.finish(callIndex: 0, result: .failure(GatedFollowingFeedServer.Failure()))
        await firstLoad.value
        #expect(timeline.phase == .failed)

        let secondLoad = Task { await timeline.load(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 2)
        let loadedFeed = feed(text: "受け取った", noticeIDs: ["n1"])
        server.finish(callIndex: 1, result: .success(loadedFeed))
        await secondLoad.value
        #expect(timeline.phase == .loaded(loadedFeed))
        #expect(center.presentedNotice?.id == "n1")

        let thirdLoad = Task { await timeline.load(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 3)
        server.finish(callIndex: 2, result: .failure(GatedFollowingFeedServer.Failure()))
        await thirdLoad.value
        #expect(timeline.phase == .loaded(loadedFeed))
    }

    // MARK: - 腸の公開とフォローの画面のフォローの一覧

    /// 読み直しが重なり、後から始めた読み直しが先に返った時、先に始めた読み直しの答えで上書きしない。
    @Test func followCodesListKeepsLatestReload() async {
        let server = GatedFollowingFeedServer()
        let center = StoolNoticeCenter(userDefaults: nil)
        let list = FollowCodesList()
        let earlier = Task { await list.reload(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 1)
        let later = Task { await list.reload(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 2)
        server.finish(callIndex: 1, result: .success(FollowingFeed(followCodes: ["NEWCODE2"], posts: [], stoolNotices: [])))
        await later.value
        server.finish(callIndex: 0, result: .success(FollowingFeed(followCodes: ["OLDCODE2"], posts: [], stoolNotices: [])))
        await earlier.value
        #expect(list.followCodes == ["NEWCODE2"])
    }

    /// 空にした後に、空にする前に始めた読み直しの答えが返っても、空のままにする。読めなかった時は前の一覧のままにする。
    @Test func followCodesListClearDiscardsInFlightReload() async {
        let server = GatedFollowingFeedServer()
        let center = StoolNoticeCenter(userDefaults: nil)
        let list = FollowCodesList()
        let first = Task { await list.reload(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 1)
        server.finish(callIndex: 0, result: .success(FollowingFeed(followCodes: ["FRND2345"], posts: [], stoolNotices: [])))
        await first.value
        #expect(list.followCodes == ["FRND2345"])
        let failing = Task { await list.reload(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 2)
        server.finish(callIndex: 1, result: .failure(GatedFollowingFeedServer.Failure()))
        await failing.value
        #expect(list.followCodes == ["FRND2345"])
        let inFlight = Task { await list.reload(server: server, noticeCenter: center) }
        await waitUntilCalled(server: server, callCount: 3)
        list.clear()
        server.finish(callIndex: 2, result: .success(FollowingFeed(followCodes: ["FRND2345"], posts: [], stoolNotices: [])))
        await inFlight.value
        #expect(list.followCodes.isEmpty)
    }

    // MARK: - Functions の答えの日時

    /// Functions が返す ISO 8601 (ミリ秒つき) の日時を読み、読めない文字列は失敗にする。投稿と知らせの両方で確かめる。
    @Test func serverResponseReadsISO8601WithMilliseconds() throws {
        let feed = try JSONDecoder().decode(
            FollowingFeed.self,
            from: Data(
                #"{"followCodes":["FRND2345"],"posts":[{"id":"p1","followCode":"FRND2345","authorName":"乳酸菌","authorBacteriumID":"b","text":"やあ","postedDateTime":"2026-12-05T00:00:00.123Z"}],"stoolNotices":[{"id":"n1","departedCount":3,"noticedDateTime":"2026-12-05T00:00:00.000Z"}]}"#
                    .utf8))
        // 0.0005 秒: 小数の秒を Double で表した時の誤差より大きく、ミリ秒の違い (0.001 秒) より小さい幅
        #expect(abs(try #require(feed.posts.first).postedDateTime.timeIntervalSince1970 - 1_796_428_800.123) < 0.0005)
        #expect(feed.stoolNotices.first?.noticedDateTime == Date(timeIntervalSince1970: 1_796_428_800))
        #expect(kingramServerDateTime(text: "12月5日") == nil)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                FollowingFeed.self,
                from: Data(#"{"followCodes":[],"posts":[],"stoolNotices":[{"id":"n1","departedCount":3,"noticedDateTime":"12月5日"}]}"#.utf8))
        }
    }

    /// うんちの知らせの形は、サーバーの形の名前 (StoolForm の rawValue) から読む。形の無い知らせ (null・キーが無い) と、このアプリの知らない形は形の無い知らせとして読む (issue #154)。
    /// 知らせだけの受け取りの答えも同じ形で読む。
    @Test func stoolNoticeFormIsReadLeniently() throws {
        let notices = try JSONDecoder().decode(
            FollowingStoolNotices.self,
            from: Data(
                #"{"followCodes":["FRND2345"],"stoolNotices":[{"id":"n1","departedCount":3,"noticedDateTime":"2026-12-05T00:00:00.000Z","form":"banana"},{"id":"n2","departedCount":1,"noticedDateTime":"2026-12-05T00:00:00.000Z","form":null},{"id":"n3","departedCount":1,"noticedDateTime":"2026-12-05T00:00:00.000Z"},{"id":"n4","departedCount":1,"noticedDateTime":"2026-12-05T00:00:00.000Z","form":"sparkly"}]}"#
                    .utf8))
        #expect(notices.followCodes == ["FRND2345"])
        #expect(notices.stoolNotices.map(\.form) == [.banana, nil, nil, nil])
        #expect(Set(StoolForm.allCases.map(\.rawValue)) == ["pellets", "hard", "banana", "soft", "watery"])
    }

    /// うんちの知らせの依頼は、形がある時だけ form のキーを送り、無い時はキーごと送らない (サーバーは無いキーを形の無い知らせとして保存する)。
    @Test func stoolNoticeRequestOmitsMissingForm() throws {
        let withForm = try JSONSerialization.jsonObject(with: JSONEncoder().encode(StoolNoticeRequest(departedCount: 2, form: .watery))) as? [String: Any]
        #expect(withForm?["form"] as? String == "watery")
        #expect(withForm?["departedCount"] as? Int == 2)
        #expect(
            (try JSONSerialization.jsonObject(with: JSONEncoder().encode(StoolNoticeRequest(departedCount: 2, form: nil))) as? [String: Any])?.keys.sorted()
                == ["departedCount"])
    }

    // MARK: - 覚える知らせの ID の数

    /// 覚える知らせの ID は、出してから覚えておく長さ (48 時間) ちょうどまでは数によらず捨てず、それを 1 秒でも過ぎたものだけを捨てる。
    @Test func rememberedStoolNoticeIDsKeepThoseShownWithinRetention() {
        let now = startOfToday
        // 知らせの寿命 (24 時間) の内に届き得る数として、前の版の上限 (200 件) を超える 300 件を覚えていても捨てない
        let remembered = rememberedStoolNoticeShownDateTimes(
            shownDateTimes: Dictionary(uniqueKeysWithValues: (0..<300).map { ("n\($0)", now.addingTimeInterval(-60)) }).merging(["atLimit": now.addingTimeInterval(-shownStoolNoticeRetention), "expired": now.addingTimeInterval(-shownStoolNoticeRetention - 1)]) { old, _ in old },
            newNoticeID: "new", now: now)
        #expect(remembered.count == 302)
        #expect(remembered["new"] == now)
        #expect(remembered["atLimit"] != nil)
        #expect(remembered["expired"] == nil)
    }

    // MARK: - うんちの知らせを送る日

    /// 今日のうんちは旅立った菌の数を返し、足したばかりで @Query の並びにまだ無いうんちも数える。前の日に足したうんちは知らせない (nil)。
    @Test func stoolNoticeIsSentOnlyForToday() throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        let meals = [MealRecord(eatenDateTime: startOfToday.addingTimeInterval(3_600), foodID: try #require(master.foods.first { $0.name == "ごぼう" }).id, grams: 100)]
        let newStool = StoolRecord(passedDateTime: startOfToday.addingTimeInterval(10 * 3_600), form: .banana)
        let now = startOfToday.addingTimeInterval(11 * 3_600)
        let todayCount = try #require(
            stoolNoticeDepartedCount(
                selectedDay: startOfToday, now: now, calendar: calendar, meals: meals, stools: [], newStool: newStool, master: master, tuning: tuning))
        #expect(todayCount > 0)
        #expect(
            todayCount
                == departedBacteriaCount(meals: meals, stools: [newStool], interval: todayInterval, master: master, tuning: tuning))
        // 足したうんちが @Query の並びに既に入っていても、2 回数えない
        #expect(
            stoolNoticeDepartedCount(
                selectedDay: startOfToday, now: now, calendar: calendar, meals: meals, stools: [newStool], newStool: newStool, master: master, tuning: tuning)
                == todayCount)
        #expect(
            stoolNoticeDepartedCount(
                selectedDay: startOfToday.addingTimeInterval(-24 * 60 * 60), now: now, calendar: calendar, meals: meals, stools: [], newStool: newStool,
                master: master, tuning: tuning) == nil)
    }

    /// その日 2 回目のうんちの知らせは、そのうんちで旅立った分だけで、1 回目の分を重ねない (その日の合計より少ない)。
    @Test func secondStoolNoticeCountsOnlyItsOwnDeparture() throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        // 300g: 2 回のうんちの後にも菌が残り、2 回目でも旅立つ菌が出る量
        let meals = [MealRecord(eatenDateTime: startOfToday.addingTimeInterval(3_600), foodID: try #require(master.foods.first { $0.name == "ごぼう" }).id, grams: 300)]
        let firstStool = StoolRecord(passedDateTime: startOfToday.addingTimeInterval(5 * 3_600), form: .banana)
        let secondStool = StoolRecord(passedDateTime: startOfToday.addingTimeInterval(10 * 3_600), form: .banana)
        let dayTotal = departedBacteriaCount(meals: meals, stools: [firstStool, secondStool], interval: todayInterval, master: master, tuning: tuning)
        let secondCount = try #require(
            stoolNoticeDepartedCount(
                selectedDay: startOfToday, now: startOfToday.addingTimeInterval(11 * 3_600), calendar: calendar, meals: meals, stools: [firstStool],
                newStool: secondStool, master: master, tuning: tuning))
        #expect(secondCount > 0)
        #expect(secondCount == dayTotal - departedBacteriaCount(meals: meals, stools: [firstStool], interval: todayInterval, master: master, tuning: tuning))
        #expect(secondCount < dayTotal)
    }
}

/// テストが決めた応答を返す URLProtocol。`fetchMaintenanceState(url:session:)` を外の Worker に通信させずに確かめるために使う
nonisolated final class StubMaintenanceURLProtocol: URLProtocol {
    /// 返す応答。nil の時は通信に失敗する。テストは 1 つずつ順に走らせる (`.serialized`) ため、共有の値で足りる
    nonisolated(unsafe) static var response: (statusCode: Int, body: String)?

    /// どの要求も受け持つ
    override class func canInit(with request: URLRequest) -> Bool { true }

    /// 要求をそのまま使う
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// 決めた応答を返すか、通信の失敗にする
    override func startLoading() {
        guard let stub = Self.response, let url = request.url,
            let httpResponse = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: nil, headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// 止める処理は無い
    override func stopLoading() {}
}

/// `StubMaintenanceURLProtocol` を通す URLSession
nonisolated func stubMaintenanceSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubMaintenanceURLProtocol.self]
    return URLSession(configuration: configuration)
}

/// サーバーとの通信の読み方 (Functions のエラーの読み替え・メンテナンス中の状態の取得) のテスト。共有の応答を使うため順に走らせる
@Suite(.serialized)
struct ServerCommunicationTests {
    /// Functions の not-found・invalid-argument・already-exists・resource-exhausted は画面の出し分けの形に読み替え、ほかの番号とほかの domain はそのまま返す
    @Test func functionsErrorsAreMappedForScreens() {
        let domain = "com.firebase.functions"
        #expect(kingramServerError(error: NSError(domain: domain, code: 5), functionsErrorDomain: domain) as? KingramServerError == .notFound)
        #expect(kingramServerError(error: NSError(domain: domain, code: 3), functionsErrorDomain: domain) as? KingramServerError == .invalidArgument)
        #expect(kingramServerError(error: NSError(domain: domain, code: 6), functionsErrorDomain: domain) as? KingramServerError == .alreadyExists)
        #expect(kingramServerError(error: NSError(domain: domain, code: 8), functionsErrorDomain: domain) as? KingramServerError == .resourceExhausted)
        // 9: failed-precondition (公開していない) は画面の出し分けに使わないため読み替えない
        #expect(kingramServerError(error: NSError(domain: domain, code: 9), functionsErrorDomain: domain) as? KingramServerError == nil)
        #expect(kingramServerError(error: NSError(domain: domain, code: 14), functionsErrorDomain: domain) as? KingramServerError == nil)
        #expect((kingramServerError(error: NSError(domain: domain, code: 14), functionsErrorDomain: domain) as NSError).code == 14)
        #expect(kingramServerError(error: NSError(domain: "other", code: 5), functionsErrorDomain: domain) as? KingramServerError == nil)
    }

    /// 200 で形の正しい応答はその状態を返し、200 以外・形の違う応答・通信の失敗はメンテナンス中でないとして返す
    @Test func fetchMaintenanceStateReadsOnlyValidResponses() async throws {
        let url = try #require(URL(string: "https://maintenance.invalid/kingram"))
        let notInMaintenance = MaintenanceState(maintenance: false, message: nil, button: nil)
        StubMaintenanceURLProtocol.response = (200, #"{"maintenance":true,"message":"止めています","button":null,"source":"cost","changedAt":"x"}"#)
        #expect(await fetchMaintenanceState(url: url, session: stubMaintenanceSession()) == MaintenanceState(maintenance: true, message: "止めています", button: nil))
        StubMaintenanceURLProtocol.response = (503, #"{"maintenance":true,"source":"cost","changedAt":"x"}"#)
        #expect(await fetchMaintenanceState(url: url, session: stubMaintenanceSession()) == notInMaintenance)
        StubMaintenanceURLProtocol.response = (200, "not json")
        #expect(await fetchMaintenanceState(url: url, session: stubMaintenanceSession()) == notInMaintenance)
        StubMaintenanceURLProtocol.response = nil
        #expect(await fetchMaintenanceState(url: url, session: stubMaintenanceSession()) == notInMaintenance)
    }
}
