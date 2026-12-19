import Foundation

/// その日に作ってもらった自分の腸の投稿 (`GutPostCache` が端末のファイルに書く 1 件)。
/// SwiftData に保存しない (`.claude/rules/swiftdata.md`: 記録から求められるものと腸内SNS の投稿は保存データにしない)。
struct ReceivedGutPosts: Codable {
    /// 受け取った日 (`feltDate(dateTime:timeZone:)` と同じ、その年月日の UTC の 0 時)
    var receivedDate: Date
    /// 最後に始めた受け取りで送った依頼。同じ日に同じ依頼で画面を開いただけなら、作らずにこの投稿を出す
    var request: GutPostRequest
    /// その日に受け取った投稿の全部。後から受け取ったものほど前に並ぶ
    var posts: [GutPost]
    /// その日に投稿を受け取った回数。次の受け取りでモデルに伝え、前の回と違う話題で書かせる
    var receivedCount: Int
    /// `request` の受け取りを始めた時の番号 (`GutPostCache.beginReceiving()` が返した番号)。`request` を、後から始めた受け取りの依頼だけで置き換えるため
    var receivingNumber: Int
}

extension ReceivedGutPosts {
    /// ファイルから読む。`receivedCount` の無いファイル (TestFlight の 1.0 (9) が書いた形) も、その日の投稿を捨てずに読む
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            receivedDate: try container.decode(Date.self, forKey: .receivedDate),
            request: try container.decode(GutPostRequest.self, forKey: .request),
            posts: try container.decode([GutPost].self, forKey: .posts),
            // 1: 回数を書かないビルドは受け取るたびに投稿を入れ替えるため、ファイルにあるのは 1 回で受け取った投稿
            receivedCount: try container.decodeIfPresent(Int.self, forKey: .receivedCount) ?? 1,
            receivingNumber: try container.decode(Int.self, forKey: .receivingNumber))
    }
}

/// 始めた受け取り 1 回 (`GutPostCache.beginReceiving()` の答え)。答えを書く時に `GutPostCache.add(posts:request:receivedDate:receiving:)` に渡す
struct GutPostReceiving {
    /// 始めた時の世代。`GutPostCache.clear()` のたびに変わり、違う時は答えを書かない
    var generation: String
    /// 始めた順の番号
    var number: Int
}

/// 引っ張って更新した時に投稿を作る回数の、`gutPostPullLimitInterval` の間の上限
// 10: owner の決定 (issue #105 の 2026-12-14 の返信) が、投稿を作るモデルを Private Cloud Compute だけにした時の数として挙げた 10 回
// (`documents/DIRECTION.md` の 2026-12-14 の行)。App Store で配るビルドを Private Cloud Compute だけにした (issue #147) ため 6 回から変えた
let gutPostPullLimit = 10

/// `gutPostPullLimit` を数える長さ (秒)
// 60: 上と同じ owner の決定の「1分間」
let gutPostPullLimitInterval: TimeInterval = 60

/// その日に受け取った投稿を、端末のファイル 1 つに置くもの。書けない・読めない時は持っていないものとして扱う。
/// 捨てるたびに変わる世代と、受け取りを始めた順の番号を隣のファイルに持つ (`add(posts:request:receivedDate:receiving:)`)。
/// 捨てる前に始めた受け取りの答えは書かない。受け取りが重なった時は、どちらの投稿も残し、依頼は後から始めた受け取りのものにする。
struct GutPostCache {
    /// 置き場所のファイル
    var fileURL: URL

    /// 世代を置くファイル (置き場所のファイルの名前に `.generation` を足したもの)
    private var generationFileURL: URL {
        fileURL.appendingPathExtension("generation")
    }

    /// 受け取りを始めた順の番号を置くファイル (置き場所のファイルの名前に `.receiving` を足したもの)
    private var receivingNumberFileURL: URL {
        fileURL.appendingPathExtension("receiving")
    }

    /// 引っ張って更新した受け取りを始めた時刻の一覧を置くファイル (置き場所のファイルの名前に `.pulls` を足したもの)
    private var pulledDateTimesFileURL: URL {
        fileURL.appendingPathExtension("pulls")
    }

    /// 引っ張って更新した受け取りを `dateTime` に始めてよいかを返す。よい時は始めたものとして数える。
    /// `dateTime` までの `gutPostPullLimitInterval` の間に `gutPostPullLimit` 回始めている時は false を返し、その回は数えない (引き続けても、最初の回から時間がたてばまた始められる)。
    /// 冪等ではない: 呼ぶたびに 1 回と数える
    func reservePull(dateTime: Date) -> Bool {
        let recentDateTimes = ((try? Data(contentsOf: pulledDateTimesFileURL)).flatMap { try? JSONDecoder().decode([Date].self, from: $0) } ?? [])
            // 0 より小さい (`dateTime` より後の) 時刻は、端末の時計が戻された時に残るもの。数えると、時計が追い付くまで始められなくなる
            .filter { (0..<gutPostPullLimitInterval).contains(dateTime.timeIntervalSince($0)) }
        guard recentDateTimes.count < gutPostPullLimit else { return false }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(recentDateTimes + [dateTime]).write(to: pulledDateTimesFileURL, options: .atomic)
        return true
    }

    /// 今の世代。`clear()` のたびに変わる。まだ 1 度も変えていない時は空文字
    func generation() -> String {
        (try? String(contentsOf: generationFileURL, encoding: .utf8)) ?? ""
    }

    /// 受け取りを始める。今の世代と、前に始めた受け取りより 1 大きい番号を返す。答えを書く時に `add(posts:request:receivedDate:receiving:)` に渡す
    func beginReceiving() -> GutPostReceiving {
        let number = ((try? String(contentsOf: receivingNumberFileURL, encoding: .utf8)).flatMap { Int($0) } ?? 0) + 1
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? String(number).write(to: receivingNumberFileURL, atomically: true, encoding: .utf8)
        return GutPostReceiving(generation: generation(), number: number)
    }

    /// 持っている投稿を返す。無い時と読めない時は nil
    func read() -> ReceivedGutPosts? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(ReceivedGutPosts.self, from: data)
    }

    /// 持っている投稿を捨てる。腸の公開の状態が変わった時に呼ぶ (公開した後に作った投稿を、公開の投稿としてサーバーに保存させるため)。無い時は何もしない
    /// 世代を新しくしてから捨てる (受け取りの途中の答えが、捨てた後に書き戻さないため)
    func clear() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? UUID().uuidString.write(to: generationFileURL, atomically: true, encoding: .utf8)
        discardPosts()
    }

    /// 持っている投稿のファイルを消す。世代は変えない。前の日に受け取った投稿を、読んだ時に消すために使う (その日の投稿だけを持つため。issue #29)
    func discardPosts() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// 受け取り `receiving` の答えの投稿 `posts` を、`receivedDate` の日に受け取った投稿の前に足して書き、足した後のその日の投稿の全部を返す。前の日の投稿は残さない。
    /// `receiving` を始めた後に捨てられた時は書かず、捨てた後に受け取ったその日の投稿があればそれを、無ければ `posts` を (同じ本文を重ねずに) 返す。書けない時も足した後の投稿は返す (次に開いた時にもう一度作るだけのため)。
    /// 同じ本文の投稿は、既にあるものとも `posts` の中でも重ねて足さない。足す投稿の時刻が、既にある一番前の投稿より古い時は、その投稿の時刻にそろえる (1 回の答えの中で 1 分ずつ前の時刻を付けるため、
    /// 数分の間に続けて引くと、上に足した投稿が下の投稿より古い時刻になる)
    func add(posts: [GutPost], request: GutPostRequest, receivedDate: Date, receiving: GutPostReceiving) -> [GutPost] {
        let existing = read().flatMap { $0.receivedDate == receivedDate ? $0 : nil }
        var texts = Set(existing?.posts.map(\.text) ?? [])
        let newPosts = posts.filter { texts.insert($0.text).inserted }
        guard generation() == receiving.generation else { return existing?.posts ?? newPosts }
        var received = ReceivedGutPosts(
            receivedDate: receivedDate, request: request, posts: newPosts, receivedCount: 1, receivingNumber: receiving.number)
        if let existing {
            received.posts =
                newPosts.map { post in
                    var post = post
                    post.postedDateTime = max(post.postedDateTime, existing.posts.first?.postedDateTime ?? post.postedDateTime)
                    return post
                } + existing.posts
            received.receivedCount = existing.receivedCount + 1
            if existing.receivingNumber > receiving.number {
                received.request = existing.request
                received.receivingNumber = existing.receivingNumber
            }
        }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(received).write(to: fileURL, options: .atomic)
        return received.posts
    }
}

/// アプリの caches の中の、その日に受け取った投稿の置き場所。端末の空きが少ない時に iOS が消してよいもの (消えたら作り直すだけ) のため caches に置く
func defaultGutPostCacheURL() -> URL {
    URL.cachesDirectory.appending(path: "ReceivedGutPosts.json")
}

/// その日の記録から自分の腸の投稿を作るもの。`DailyGutPostSource` が、作った投稿をその日の投稿に足していく。
/// App Store で配るビルドは Private Cloud Compute (`PrivateCloudComputeGutPostGenerator`) だけを使う (issue #147)
protocol GutPostGenerator {
    /// 記録の一部を送る前に、利用者の許可を確かめる機能 (送り先ごとに分かれる)
    var consentFeature: AIConsentFeature { get }

    /// 作った投稿を、腸を公開している間にサーバーへ送って公開の投稿にしてもらうか。
    /// false: 作る時にサーバーが公開の投稿への保存まで済ませる道 (開発者メニューで選ぶ Claude の道。送ると二重に保存される)
    var submitsToPublicGut: Bool { get }

    /// `request` を話題にした投稿を新しい順に返す。`previousGenerationCount` はその日に既に作った回数 (回数ごとに違う話題で書かせる。issue #105)。
    /// 作れない時 (使えない・1 日の枠を使い切った・失敗した・残してよい投稿が 0 件) は nil
    func generatedPosts(request: GutPostRequest, previousGenerationCount: Int) async -> [GutPost]?
}

/// Private Cloud Compute (`writer`) に自分の腸の投稿を書いてもらう `GutPostGenerator` (issue #98・#147)
struct PrivateCloudComputeGutPostGenerator: GutPostGenerator {
    /// 投稿を書くモデル
    var writer: any GutPostWriter
    /// 書き手にしてよい菌の一覧 (同梱の Master.json の菌)
    var bacteria: [Bacterium]
    /// 投稿の中の名前を禁止する語に数えない食材の一覧 (同梱の Master.json の食材)
    var foods: [Food]
    /// 書き方の見本 (同梱の SampleGutPosts.json)
    var samplePosts: [GutPost]
    /// 今の時刻
    var now: () -> Date = { Date() }

    /// Apple の Private Cloud Compute に送ることへの許可
    var consentFeature: AIConsentFeature { .gutPost }

    /// true: Private Cloud Compute が書いた投稿は、端末が送るまでサーバーに無いため
    var submitsToPublicGut: Bool { true }

    /// モデルが書いた投稿のうち、残してよいものを新しい順に返す。モデルが答えない時と、残してよい投稿が無い時は nil
    func generatedPosts(request: GutPostRequest, previousGenerationCount: Int) async -> [GutPost]? {
        guard
            let drafts = try? await writer.drafts(
                instructions: gutPostInstructions(bacteria: bacteria, samplePosts: samplePosts),
                prompt: gutPostPrompt(request: request, previousGenerationCount: previousGenerationCount))
        else { return nil }
        let posts = allowedGutPosts(drafts: drafts, bacteria: bacteria, foods: foods, now: now())
        return posts.isEmpty ? nil : posts
    }
}

#if DEVELOPER_MENU
    /// 自分のサーバー (`generateGutPosts`) を通して Claude に投稿を作ってもらう `GutPostGenerator`。開発者メニューで選んだ時だけ使う (issue #29・#147)
    struct ServerGutPostGenerator: GutPostGenerator {
        /// 投稿を作ってもらうサーバー
        var server: any KingramServer

        /// サーバーを通して Anthropic の Claude に送ることへの許可
        var consentFeature: AIConsentFeature { .gutPostByClaude }

        /// false: `generateGutPosts` は、腸を公開している時に公開の投稿への保存まで済ませるため
        var submitsToPublicGut: Bool { false }

        /// サーバーが作った投稿を返す。上限に達した答えと通信の失敗は nil
        func generatedPosts(request: GutPostRequest, previousGenerationCount: Int) async -> [GutPost]? {
            guard case .posts(let posts)? = try? await server.generateGutPosts(request: request, previousGenerationCount: previousGenerationCount) else { return nil }
            return posts
        }
    }
#endif

/// `model` で投稿を作る `GutPostGenerator` を返す。`writer` は Private Cloud Compute のモデル (このビルド・端末で使えない時は nil)、`server` は自分のサーバー。
/// 作れない時 (Private Cloud Compute を使えない・Claude の道でサーバーが無い) は nil
func makeGutPostGenerator(model: GutPostModel, writer: (any GutPostWriter)?, server: (any KingramServer)?, master: Master, samplePosts: [GutPost]) -> (any GutPostGenerator)? {
    switch model {
    case .privateCloudCompute:
        writer.map { PrivateCloudComputeGutPostGenerator(writer: $0, bacteria: master.bacteria, foods: master.foods, samplePosts: samplePosts) }
    #if DEVELOPER_MENU
        case .server:
            server.map { ServerGutPostGenerator(server: $0) }
    #endif
    }
}

/// 自分の腸の投稿を `generator` に作ってもらい、その日の投稿に足していく `GutPostSource` (issue #29・#147)。
/// - 画面を開いただけの時は、その日に同じ依頼 (記録が変わっていない) で受け取った投稿があれば、作らずにそれを返す
/// - 引っ張って更新した時と、記録が変わった時は、作った投稿を、その日に受け取った投稿の前に足して返す (issue #105)
/// - 作れない時 (`generator` が nil・使えない・枠を使い切った・失敗した) と、短い間に引きすぎて作らない時 (`GutPostCache.reservePull(dateTime:)`) は、その日に受け取った投稿をそのまま、無ければ同梱の見本を返す
/// - 利用者が記録の一部を送ることを許可していない時 (`isSendingAllowed` が false) は、作らず、その日に受け取った投稿をそのまま、無ければ同梱の見本を返す (issue #144)
/// - `generator` が公開の投稿を端末から送る道 (`submitsToPublicGut`) の時は、新しく足した投稿だけを、腸を公開している時だけ `server` に送る (同梱の見本と前に受け取った投稿は送らない。issue #147)
struct DailyGutPostSource: GutPostSource {
    /// 投稿を作るもの。このビルド・端末で作れない時は nil で、いつも代わりの投稿を返す
    var generator: (any GutPostGenerator)?
    /// 作った投稿を公開の投稿として送るサーバー。nil の時 (Firebase の設定の無いビルド) は送らない
    var server: (any KingramServer)?
    /// 代わりに出す同梱の見本
    var sampleSource: SampleGutPostSource
    /// その日に受け取った投稿の置き場所
    var cache: GutPostCache
    /// 利用者がその日の記録の一部を、機能 (`GutPostGenerator.consentFeature`。送り先ごとに分かれる) で送ることを許可しているか (`AIConsentStore.isAllowed(feature:)`)。
    /// 受け取るたびに読む (記録の後の先読みも、許可の答えが変わった後に始めた受け取りも、その時の答えで送るかを決めるため)
    var isSendingAllowed: (AIConsentFeature) -> Bool
    /// 端末が確かめた自分の腸の公開の状態。公開していないと確かめてある時は、送る前にサーバーで確かめず送らない (issue #154 の費用の歯止め)。
    /// サーバーで確かめた結果をここに覚える
    var sharingSettings: GutSharingSettings? = nil  // nil: 端末の公開の状態を持たない呼び出し元 (テスト) は、前と同じく送るたびにサーバーで確かめるため
    /// 今の時刻
    var now: () -> Date = { Date() }

    /// true: 置き場所にあるその日の投稿に足し、足した後の全部を返すため
    var returnsAllPostsOfDay: Bool { true }

    /// 投稿を作れる時だけ、`generator` の送り先への許可を聞く (作れない端末に、送らないものの許可を聞かないため)
    var sendingConsentFeature: AIConsentFeature? { generator?.consentFeature }

    /// `request` の日の投稿を返す。投げるのは見本の読み出しが失敗した時だけ
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        let today = feltDate(dateTime: now(), timeZone: .current)
        let receivedBefore = todayReceivedPosts(today: today)
        guard let generator, isSendingAllowed(generator.consentFeature) else {
            if let receivedBefore { return receivedBefore.posts }
            return try await sampleSource.posts()
        }
        if !isPulled, let receivedBefore, receivedBefore.request == request {
            return receivedBefore.posts
        }
        if isPulled, !cache.reservePull(dateTime: now()) {
            if let receivedBefore { return receivedBefore.posts }
            return try await sampleSource.posts()
        }
        let receiving = cache.beginReceiving()
        // 0: その日にまだ受け取っていない時
        let generatedPosts = await generator.generatedPosts(request: request, previousGenerationCount: receivedBefore?.receivedCount ?? 0)
        // 受け取りの途中 (公開の投稿を送るのを待つ間を含む) に日が変わった時は、受け取った投稿 (前の日の記録への投稿) を書かず出さない (日が変わったら持ち越さない。issue #29)
        if feltDate(dateTime: now(), timeZone: .current) == today, let generatedPosts {
            let postsOfDay = cache.add(posts: generatedPosts, request: request, receivedDate: today, receiving: receiving)
            if generator.submitsToPublicGut {
                // 同じ本文で足されなかった投稿は送らない (前に送ったものを重ねて保存させないため)
                await submitToPublicGut(
                    posts: generatedPosts.filter { generatedPost in postsOfDay.contains { $0.id == generatedPost.id } }, receiving: receiving)
            }
            if feltDate(dateTime: now(), timeZone: .current) == today {
                return postsOfDay
            }
        }
        // 受け取りの途中に日が変わった時と、重なった受け取りが答えを書いた時のため、待った後の日付で読み直す
        if let todayReceived = todayReceivedPosts(today: feltDate(dateTime: now(), timeZone: .current)) {
            return todayReceived.posts
        }
        return try await sampleSource.posts()
    }

    /// 腸を公開している時だけ、`posts` を公開の投稿として `server` に送る。公開しているかは送る前にサーバーで確かめ (確かめた結果は、確かめる間に公開の状態を変えていない時だけ `sharingSettings` に覚える)、
    /// 確かめられない時と送れない時は送らない (送れなかった投稿は、フォローした人に出ないだけで、自分の画面には出ているため、送り直さない)。
    /// 公開していないと端末で確かめてある時は、サーバーで確かめずに送らない。
    /// `receiving` を始めた後に置き場所を空にした時 (公開した時・公開をやめた時) は送らない (公開する前に作った投稿を公開の投稿にしないため)
    private func submitToPublicGut(posts: [GutPost], receiving: GutPostReceiving) async {
        guard let server, !posts.isEmpty, sharingSettings?.isPublished != false, let myPublicGut = try? await server.fetchMyPublicGut(),
            cache.generation() == receiving.generation
        else { return }
        sharingSettings?.recordPublished(isPublished: myPublicGut.followCode != nil)
        guard myPublicGut.followCode != nil else { return }
        _ = try? await server.submitGutPosts(
            posts: posts.compactMap(gutPostDraft(post:)))
    }

    /// `today` に受け取った投稿を返す。無い時は nil。前の日に受け取った投稿があれば、置き場所から消して nil を返す
    private func todayReceivedPosts(today: Date) -> ReceivedGutPosts? {
        guard let received = cache.read() else { return nil }
        guard received.receivedDate == today else {
            cache.discardPosts()
            return nil
        }
        return received
    }
}
