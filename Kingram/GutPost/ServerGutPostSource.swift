import Foundation

/// その日に最後にサーバーから受け取った自分の腸の投稿 (`GutPostCache` が端末のファイルに書く 1 件)。
/// SwiftData に保存しない (`.claude/rules/swiftdata.md`: 記録から求められるものと腸内SNS の投稿は保存データにしない)。
struct ReceivedGutPosts: Codable {
    /// 受け取った日 (`feltDate(dateTime:timeZone:)` と同じ、その年月日の UTC の 0 時)
    var receivedDate: Date
    /// 受け取った時に送った依頼。同じ日に同じ依頼なら、サーバーを呼ばずにこの投稿を出す
    var request: GutPostRequest
    /// 受け取った投稿
    var posts: [GutPost]
    /// この投稿の受け取りを始めた時の番号 (`GutPostCache.beginReceiving()` が返した番号)。後から始めた受け取りの答えだけで置き換えるため
    var receivingNumber: Int
}

/// 始めた受け取り 1 回 (`GutPostCache.beginReceiving()` の答え)。答えを書く時に `GutPostCache.write(received:receiving:)` に渡す
struct GutPostReceiving {
    /// 始めた時の世代。`GutPostCache.clear()` のたびに変わり、違う時は答えを書かない
    var generation: String
    /// 始めた順の番号。書いてある投稿の番号より大きい時だけ書く
    var number: Int
}

/// その日に最後に受け取った投稿を、端末のファイル 1 つに置くもの。書けない・読めない時は持っていないものとして扱う。
/// 捨てるたびに変わる世代と、受け取りを始めた順の番号を隣のファイルに持つ (`write(received:receiving:)`)。
/// 捨てる前に始めた受け取りの答えは書かず、先に始めた受け取りの答えは、後から始めた受け取りの答えを上書きしない。
/// 後から始めた受け取りが失敗した時は、先に始めた受け取りの答えを書く (同じ依頼が重なった時に、受け取れた投稿を捨てないため)。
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

    /// 今の世代。`clear()` のたびに変わる。まだ 1 度も変えていない時は空文字
    func generation() -> String {
        (try? String(contentsOf: generationFileURL, encoding: .utf8)) ?? ""
    }

    /// 受け取りを始める。今の世代と、前に始めた受け取りより 1 大きい番号を返す。答えを書く時に `write(received:receiving:)` に渡す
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

    /// `receiving` を始めた後に捨てられておらず、書いてある投稿より後に始めた受け取りの時だけ、`received` (その受け取りの答え) で置き換える。
    /// そうでない時と書けない時は何もしない (書けない時は、次に開いた時にもう一度サーバーを呼ぶだけのため)
    func write(received: ReceivedGutPosts, receiving: GutPostReceiving) {
        guard generation() == receiving.generation, (read()?.receivingNumber ?? 0) < receiving.number else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(received).write(to: fileURL, options: .atomic)
    }
}

/// アプリの caches の中の、その日に受け取った投稿の置き場所。端末の空きが少ない時に iOS が消してよいもの (消えたらサーバーを呼び直すだけ) のため caches に置く
func defaultGutPostCacheURL() -> URL {
    URL.cachesDirectory.appending(path: "ReceivedGutPosts.json")
}

/// サーバーの AI に自分の腸の投稿を作ってもらう `GutPostSource` (issue #29)。
/// - その日に同じ依頼 (記録が変わっていない) で受け取った投稿があれば、サーバーを呼ばずにそれを返す
/// - 上限に達した答え・通信の失敗・サーバーが無い (Firebase の設定の無いビルド) 時は、その日に最後に受け取った投稿を、無ければ同梱の見本を返す
struct ServerGutPostSource: GutPostSource {
    /// 投稿を作ってもらうサーバー。nil の時はいつも代わりの投稿を返す
    var server: (any KingramServer)?
    /// 代わりに出す同梱の見本
    var sampleSource: SampleGutPostSource
    /// その日に受け取った投稿の置き場所
    var cache: GutPostCache
    /// 今の時刻
    var now: () -> Date = { Date() }

    /// `request` の日の投稿を返す。投げるのは見本の読み出しが失敗した時だけ
    func posts(request: GutPostRequest) async throws -> [GutPost] {
        let today = feltDate(dateTime: now(), timeZone: .current)
        if let todayReceived = todayReceivedPosts(today: today), todayReceived.request == request {
            return todayReceived.posts
        }
        let receiving = cache.beginReceiving()
        let answer = try? await server?.generateGutPosts(request: request)
        // 受け取りの途中に日が変わった時は、受け取った投稿 (前の日の記録への投稿) を書かず出さない (日が変わったら持ち越さない。issue #29)
        let todayAfterReceiving = feltDate(dateTime: now(), timeZone: .current)
        if todayAfterReceiving == today, case .posts(let posts)? = answer {
            cache.write(received: ReceivedGutPosts(receivedDate: today, request: request, posts: posts, receivingNumber: receiving.number), receiving: receiving)
            return posts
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
