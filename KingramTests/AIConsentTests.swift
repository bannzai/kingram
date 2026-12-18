import Foundation
import Testing

@testable import Kingram

/// 外部の AI (Anthropic の Claude) に送る前の許可 (issue #144) のテスト。許可の答えの保存と、許可の有無で送る・送らないが分かれること。
@MainActor
struct AIConsentTests {
    /// 同梱の見本の投稿
    let samplePosts: [GutPost]

    /// 同梱の見本の投稿を読む
    init() throws {
        samplePosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
    }

    /// テストごとに別の名前の UserDefaults (テストどうしと端末の答えを持ち越さないため)
    func temporaryUserDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "AIConsentTests-\(UUID().uuidString)"))
    }

    /// `server` に頼み、送ってよいかを `isSendingAllowed` で読む `ServerGutPostSource`。テストごとに別のファイルに投稿を置く
    func source(server: CountingKingramServer, isSendingAllowed: @escaping () -> Bool) -> ServerGutPostSource {
        ServerGutPostSource(
            server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3),
            cache: GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "AIConsentTests-\(UUID().uuidString).json")),
            isSendingAllowed: isSendingAllowed)
    }

    /// 本文が `text` の投稿 1 件
    func post(text: String) -> GutPost {
        GutPost(id: UUID(), author: GutPostAuthor(name: "ビフィズス菌", handle: "bifido", bacteriumID: nil), text: text, postedDateTime: Date())
    }

    // MARK: - 答えの保存

    /// まだ聞いていない機能は答えが無く、送ってよいとしない。
    @Test(arguments: AIConsentFeature.allCases) func unansweredFeatureIsNotAllowed(feature: AIConsentFeature) throws {
        let aiConsentStore = AIConsentStore(userDefaults: try temporaryUserDefaults())
        #expect(aiConsentStore.answer(feature: feature) == nil)
        #expect(!aiConsentStore.isAllowed(feature: feature))
    }

    /// 許可した答えだけが送ってよいになり、断った答えは送ってよいにならない。答えは同じ UserDefaults から作り直しても残る。
    @Test(arguments: [(AIConsentAnswer.allowed, true), (AIConsentAnswer.denied, false)])
    func recordedAnswerIsKeptAcrossLaunches(answer: AIConsentAnswer, expectsAllowed: Bool) throws {
        let userDefaults = try temporaryUserDefaults()
        AIConsentStore(userDefaults: userDefaults).record(answer: answer, feature: .gutPost)
        let relaunched = AIConsentStore(userDefaults: userDefaults)
        #expect(relaunched.answer(feature: .gutPost) == answer)
        #expect(relaunched.isAllowed(feature: .gutPost) == expectsAllowed)
    }

    /// 1 つの機能に答えても、ほかの機能の答えは変わらない (送るものが違うため、機能ごとに聞く)。
    @Test func answersAreSeparatedByFeature() throws {
        let aiConsentStore = AIConsentStore(userDefaults: try temporaryUserDefaults())
        aiConsentStore.record(answer: .allowed, feature: .mealPhoto)
        #expect(aiConsentStore.isAllowed(feature: .mealPhoto))
        #expect(aiConsentStore.answer(feature: .gutPost) == nil)
        #expect(!aiConsentStore.isAllowed(feature: .gutPost))
    }

    /// 許可した後に断ると、送ってよいでなくなる (「このアプリについて」の切り替えでオフにした時)。
    @Test func denyingAfterAllowingStopsSending() throws {
        let aiConsentStore = AIConsentStore(userDefaults: try temporaryUserDefaults())
        aiConsentStore.record(answer: .allowed, feature: .gutPost)
        aiConsentStore.record(answer: .denied, feature: .gutPost)
        #expect(!aiConsentStore.isAllowed(feature: .gutPost))
    }

    /// UserDefaults を渡さない時 (UI テスト) は答えを書かない。同じ名前の UserDefaults に前の答えがあっても読まない。
    @Test func storeWithoutUserDefaultsDoesNotPersist() throws {
        AIConsentStore(userDefaults: nil).record(answer: .allowed, feature: .gutPost)
        #expect(AIConsentStore(userDefaults: nil).answer(feature: .gutPost) == nil)
    }

    /// UserDefaults に知らない値が書かれている時は、まだ聞いていないものとして扱う (送らない)。
    @Test func unknownStoredValueIsTreatedAsUnanswered() throws {
        let userDefaults = try temporaryUserDefaults()
        userDefaults.set("yes", forKey: AIConsentFeature.gutPost.userDefaultsKey)
        #expect(AIConsentStore(userDefaults: userDefaults).answer(feature: .gutPost) == nil)
    }

    // MARK: - 腸内SNS の投稿

    /// 送ることを許可していない時は、画面を開いた時も引っ張った時もサーバーを呼ばず、同梱の見本を返す。
    @Test(arguments: [false, true]) func gutPostsAreNotSentWithoutConsent(isPulled: Bool) async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI の投稿")]))
        let posts = try await source(server: server, isSendingAllowed: { false })
            .posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: isPulled)
        #expect(server.receivedRequests.isEmpty)
        #expect(!posts.isEmpty)
        #expect(Set(posts.map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
    }

    /// 送ることを許可している時は、サーバーを 1 回呼び、その投稿を返す。
    @Test func gutPostsAreSentWithConsent() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI の投稿")]))
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let posts = try await source(server: server, isSendingAllowed: { true }).posts(request: request, isPulled: false)
        #expect(server.receivedRequests == [request])
        #expect(posts.map(\.text) == ["AI の投稿"])
    }

    /// 許可の答えは受け取るたびに読む。断っている間は呼ばず、許可した後の受け取りで初めて呼ぶ。許可を取り消した後はまた呼ばず、その日に受け取った投稿を返す。
    @Test func consentIsReadOnEachReceiving() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI の投稿")]))
        var isSendingAllowed = false
        let gutPostSource = source(server: server, isSendingAllowed: { isSendingAllowed })
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(server.receivedRequests.isEmpty)
        isSendingAllowed = true
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(server.receivedRequests.count == 1)
        isSendingAllowed = false
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI の投稿"])
        #expect(server.receivedRequests.count == 1)
    }

    /// 記録の後の先読み (腸内SNS の画面を開く前に画面の裏で受け取る道) も、許可していない時はサーバーを呼ばない。
    @Test func prefetchDoesNotSendWithoutConsent() async {
        let server = CountingKingramServer(gutPostAnswer: .posts([post(text: "AI の投稿")]))
        let today = dayInterval(date: .now, calendar: .current)
        await GutSNSTimeline().prefetch(
            source: source(server: server, isSendingAllowed: { false }), request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil),
            requestDay: today, delay: .zero, now: { today.start })
        #expect(server.receivedRequests.isEmpty)
    }

    // MARK: - 写真

    /// 写真を送ることを許可していない時は、サーバーを呼ばずに nil (何もしていない状態) を返す。
    @Test func mealPhotoIsNotSentWithoutConsent() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.mealPhotoAnswer = .foodIDs(["food:mext-8-2023:06084"])
        #expect(await mealPhotoAnalysis(server: server, jpegData: Data([0xFF, 0xD8]), isSendingAllowed: false) == nil)
        #expect(server.receivedMealPhotoCount == 0)
    }

    /// 写真を送ることを許可している時は、サーバーを 1 回呼び、答えを候補・上限・失敗にする。
    @Test func mealPhotoIsSentWithConsent() async {
        for testCase: (answer: MealPhotoAnswer?, expected: MealPhotoAnalysis) in [
            (.foodIDs(["food:mext-8-2023:06084"]), .candidates(["food:mext-8-2023:06084"])),
            (.limitReached, .limitReached),
            (nil, .failed),
        ] {
            let server = CountingKingramServer(gutPostAnswer: nil)
            server.mealPhotoAnswer = testCase.answer
            #expect(await mealPhotoAnalysis(server: server, jpegData: Data([0xFF, 0xD8]), isSendingAllowed: true) == testCase.expected)
            #expect(server.receivedMealPhotoCount == 1)
        }
    }
}
