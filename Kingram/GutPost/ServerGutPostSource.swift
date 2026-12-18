import Foundation

/// その日にサーバーから受け取った自分の腸の投稿 (`GutPostCache` が端末のファイルに書く 1 件)。
/// SwiftData に保存しない (`.claude/rules/swiftdata.md`: 記録から求められるものと腸内SNS の投稿は保存データにしない)。
struct ReceivedGutPosts: Codable {
    /// 受け取った日 (`feltDate(dateTime:timeZone:)` と同じ、その年月日の UTC の 0 時)
    var receivedDate: Date
    /// 最後に始めた受け取りで送った依頼。同じ日に同じ依頼で画面を開いただけなら、サーバーを呼ばずにこの投稿を出す
    var request: GutPostRequest
    /// その日に受け取った投稿の全部。後から受け取ったものほど前に並ぶ
    var posts: [GutPost]
    /// その日に投稿を受け取った回数。次の受け取りでサーバーに伝え、前の回と違う話題で書かせる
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

/// 引っ張って更新した時にサーバーを呼ぶ回数の、`gutPostPullLimitInterval` の間の上限
// 6: owner の決定 (issue #105 の 2026-12-14 の返信「1分間に6回までとか」)。投稿を作るモデルを Private Cloud Compute だけにした時に見直す
let gutPostPullLimit = 6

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

    /// 持っている投稿を捨てる。腸の公開の状態が変わった時に呼ぶ (公開した後の投稿をサーバーに作らせ、公開の投稿に保存させるため)。無い時は何もしない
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
    /// `receiving` を始めた後に捨てられた時は書かず、捨てた後に受け取ったその日の投稿があればそれを、無ければ `posts` を (同じ本文を重ねずに) 返す。書けない時も足した後の投稿は返す (次に開いた時にもう一度サーバーを呼ぶだけのため)。
    /// 同じ本文の投稿は、既にあるものとも `posts` の中でも重ねて足さない。足す投稿の時刻が、既にある一番前の投稿より古い時は、その投稿の時刻にそろえる (サーバーは 1 回の答えの中で 1 分ずつ前の時刻を付けるため、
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

/// アプリの caches の中の、その日に受け取った投稿の置き場所。端末の空きが少ない時に iOS が消してよいもの (消えたらサーバーを呼び直すだけ) のため caches に置く
func defaultGutPostCacheURL() -> URL {
    URL.cachesDirectory.appending(path: "ReceivedGutPosts.json")
}

/// サーバーの AI に自分の腸の投稿を作ってもらう `GutPostSource` (issue #29)。
/// - 画面を開いただけの時は、その日に同じ依頼 (記録が変わっていない) で受け取った投稿があれば、サーバーを呼ばずにそれを返す
/// - 引っ張って更新した時と、記録が変わった時は、サーバーに作らせた投稿を、その日に受け取った投稿の前に足して返す (issue #105)
/// - 上限に達した答え・通信の失敗・サーバーが無い (Firebase の設定の無いビルド) 時と、短い間に引きすぎてサーバーを呼ばない時 (`GutPostCache.reservePull(dateTime:)`) は、その日に受け取った投稿をそのまま、無ければ同梱の見本を返す
/// - 利用者が外部の AI に送ることを許可していない時 (`isSendingAllowed` が false) は、サーバーを呼ばず、その日に受け取った投稿をそのまま、無ければ同梱の見本を返す (issue #144)
struct ServerGutPostSource: GutPostSource {
    /// 投稿を作ってもらうサーバー。nil の時はいつも代わりの投稿を返す
    var server: (any KingramServer)?
    /// 代わりに出す同梱の見本
    var sampleSource: SampleGutPostSource
    /// その日に受け取った投稿の置き場所
    var cache: GutPostCache
    /// 利用者がその日の記録の一部を外部の AI に送ることを許可しているか (`AIConsentStore.isAllowed(feature: .gutPost)`)。
    /// 受け取るたびに読む (記録の後の先読みも、許可の答えが変わった後に始めた受け取りも、その時の答えで送るかを決めるため)
    var isSendingAllowed: () -> Bool
    /// 今の時刻
    var now: () -> Date = { Date() }

    /// true: 置き場所にあるその日の投稿に足し、足した後の全部を返すため
    var returnsAllPostsOfDay: Bool { true }

    /// `request` の日の投稿を返す。投げるのは見本の読み出しが失敗した時だけ
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        let today = feltDate(dateTime: now(), timeZone: .current)
        let receivedBefore = todayReceivedPosts(today: today)
        guard isSendingAllowed() else {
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
        let answer = try? await server?.generateGutPosts(request: request, previousGenerationCount: receivedBefore?.receivedCount ?? 0)
        // 受け取りの途中に日が変わった時は、受け取った投稿 (前の日の記録への投稿) を書かず出さない (日が変わったら持ち越さない。issue #29)
        let todayAfterReceiving = feltDate(dateTime: now(), timeZone: .current)
        if todayAfterReceiving == today, case .posts(let posts)? = answer {
            return cache.add(posts: posts, request: request, receivedDate: today, receiving: receiving)
        }
        // 受け取りの途中に日が変わった時と、重なった受け取りが答えを書いた時のため、待った後の日付で読み直す
        if let todayReceived = todayReceivedPosts(today: todayAfterReceiving) {
            return todayReceived.posts
        }
        return try await sampleSource.posts()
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
