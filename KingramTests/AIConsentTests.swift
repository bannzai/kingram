import Foundation
import Testing

@testable import Kingram

/// 外部の AI (Apple の Private Cloud Compute) に送る前の許可 (issue #144・#147) のテスト。許可の答えの保存と、許可の有無で送る・送らないが分かれること。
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

    /// `writer` に書かせ、送り先への許可を `isSendingAllowed` で読む `DailyGutPostSource`。テストごとに別のファイルに投稿を置く
    func source(writer: FakeGutPostWriter, isSendingAllowed: @escaping (AIConsentFeature) -> Bool) throws -> DailyGutPostSource {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        return DailyGutPostSource(
            generator: PrivateCloudComputeGutPostGenerator(writer: writer, bacteria: master.bacteria, foods: master.foods, samplePosts: samplePosts), server: nil,
            sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3),
            cache: GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "AIConsentTests-\(UUID().uuidString).json")),
            isSendingAllowed: isSendingAllowed)
    }

    /// 本文が `text` の、残してよい下書き 1 件 (書き手はビフィズス菌)
    func draft(text: String) -> GutPostDraft {
        GutPostDraft(authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido_01", authorBacteriumID: "bacterium:genus:bifidobacterium", text: text)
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

    /// 送り先が Anthropic の Claude だった時の許可 (キー `aiConsent.gutPost`) は、Apple の Private Cloud Compute に送る許可として読まず、聞き直す (issue #147)。
    @Test func consentForClaudeIsNotReadAsConsentForPrivateCloudCompute() throws {
        let userDefaults = try temporaryUserDefaults()
        userDefaults.set(AIConsentAnswer.allowed.rawValue, forKey: "aiConsent.gutPost")
        let aiConsentStore = AIConsentStore(userDefaults: userDefaults)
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

    /// 送ることを許可していない時は、画面を開いた時も引っ張った時もモデルに送らず、同梱の見本を返す。
    @Test(arguments: [false, true]) func gutPostsAreNotSentWithoutConsent(isPulled: Bool) async throws {
        let writer = FakeGutPostWriter(answer: [draft(text: "AI の投稿")])
        let posts = try await source(writer: writer, isSendingAllowed: { _ in false })
            .posts(request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil), isPulled: isPulled)
        #expect(writer.receivedArguments.isEmpty)
        #expect(!posts.isEmpty)
        #expect(Set(posts.map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
    }

    /// 送ることを許可している時は、モデルに 1 回送り、その投稿を返す。
    @Test func gutPostsAreSentWithConsent() async throws {
        let writer = FakeGutPostWriter(answer: [draft(text: "AI の投稿")])
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        let posts = try await source(writer: writer, isSendingAllowed: { _ in true }).posts(request: request, isPulled: false)
        #expect(try writer.receivedArguments.map { try decodedGutPostPrompt(prompt: $0.prompt) } == [DecodedGutPostPrompt(request: request, topicSentence: nil)])
        #expect(posts.map(\.text) == ["AI の投稿"])
    }

    /// 許可の答えは受け取るたびに読む。断っている間は送らず、許可した後の受け取りで初めて送る。許可を取り消した後はまた送らず、その日に受け取った投稿を返す。
    @Test func consentIsReadOnEachReceiving() async throws {
        let writer = FakeGutPostWriter(answer: [draft(text: "AI の投稿")])
        var isSendingAllowed = false
        let gutPostSource = try source(writer: writer, isSendingAllowed: { _ in isSendingAllowed })
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(writer.receivedArguments.isEmpty)
        isSendingAllowed = true
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(writer.receivedArguments.count == 1)
        isSendingAllowed = false
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["AI の投稿"])
        #expect(writer.receivedArguments.count == 1)
    }

    #if DEVELOPER_MENU
        /// 送る許可は送り先ごとに読む。開発者メニューで Claude の道を選んだ時は、Apple の Private Cloud Compute に送る許可 (`gutPost`) だけではサーバーに送らず、
        /// Claude に送る許可 (`gutPostByClaude`) がある時だけ送る。Private Cloud Compute の道は Claude に送る許可だけでは送らない
        @Test func consentIsReadPerDestination() async throws {
            let server = CountingKingramServer(gutPostAnswer: .posts([]))
            let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
            let claudeSource = { (allowedFeature: AIConsentFeature) in
                DailyGutPostSource(
                    generator: ServerGutPostGenerator(server: server), server: server, sampleSource: SampleGutPostSource(samplePosts: self.samplePosts, postsPerOpen: 3),
                    cache: GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "AIConsentTests-\(UUID().uuidString).json")),
                    isSendingAllowed: { $0 == allowedFeature })
            }
            #expect(claudeSource(.gutPost).sendingConsentFeature == .gutPostByClaude)
            _ = try await claudeSource(.gutPost).posts(request: request, isPulled: false)
            #expect(server.receivedRequests.isEmpty)
            _ = try await claudeSource(.gutPostByClaude).posts(request: request, isPulled: false)
            #expect(server.receivedRequests == [request])

            let writer = FakeGutPostWriter(answer: [draft(text: "AI の投稿")])
            _ = try await source(writer: writer, isSendingAllowed: { $0 == .gutPostByClaude }).posts(request: request, isPulled: false)
            #expect(writer.receivedArguments.isEmpty)
            _ = try await source(writer: writer, isSendingAllowed: { $0 == .gutPost }).posts(request: request, isPulled: false)
            #expect(writer.receivedArguments.count == 1)
        }

        /// Claude に送る許可は、送り先が Claude だった時のキー (`aiConsent.gutPost`) をそのまま読み、Private Cloud Compute の許可とは別に残る
        @Test func consentForClaudeIsKeptSeparately() throws {
            let userDefaults = try temporaryUserDefaults()
            userDefaults.set(AIConsentAnswer.allowed.rawValue, forKey: "aiConsent.gutPost")
            let aiConsentStore = AIConsentStore(userDefaults: userDefaults)
            #expect(aiConsentStore.isAllowed(feature: .gutPostByClaude))
            aiConsentStore.record(answer: .allowed, feature: .gutPost)
            aiConsentStore.record(answer: .denied, feature: .gutPostByClaude)
            #expect(aiConsentStore.isAllowed(feature: .gutPost))
            #expect(!aiConsentStore.isAllowed(feature: .gutPostByClaude))
        }
    #endif

    /// 記録の後の先読み (腸内SNS の画面を開く前に画面の裏で受け取る道) も、許可していない時はモデルに送らない。
    @Test func prefetchDoesNotSendWithoutConsent() async throws {
        let writer = FakeGutPostWriter(answer: [draft(text: "AI の投稿")])
        let today = dayInterval(date: .now, calendar: .current)
        await GutSNSTimeline().prefetch(
            source: try source(writer: writer, isSendingAllowed: { _ in false }), request: GutPostRequest(meals: [], walkMinutes: 10, stool: nil),
            requestDay: today, delay: .zero, now: { today.start })
        #expect(writer.receivedArguments.isEmpty)
    }
}
