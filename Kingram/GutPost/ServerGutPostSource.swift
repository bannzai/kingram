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
}

/// その日に最後に受け取った投稿を、端末のファイル 1 つに置くもの。書けない・読めない時は持っていないものとして扱う。
/// 受け取りを始めるたびと捨てるたびに変わる世代を隣のファイルに持ち、一番新しく始めた受け取りの答えだけを書く (`write(received:generation:)`)。
/// 先に始めた受け取りの答えが後から返っても、後から始めた受け取りの答えや、捨てた後の空の状態を上書きしない。
struct GutPostCache {
    /// 置き場所のファイル
    var fileURL: URL

    /// 世代を置くファイル (置き場所のファイルの名前に `.generation` を足したもの)
    private var generationFileURL: URL {
        fileURL.appendingPathExtension("generation")
    }

    /// 今の世代。`beginReceiving()` と `clear()` のたびに変わる。まだ 1 度も変えていない時は空文字
    func generation() -> String {
        (try? String(contentsOf: generationFileURL, encoding: .utf8)) ?? ""
    }

    /// 受け取りを始める。世代を新しくして返す。答えを書く時に `write(received:generation:)` に渡す
    func beginReceiving() -> String {
        renewGeneration()
    }

    /// 世代を新しい値に置き換えて返す
    private func renewGeneration() -> String {
        let newGeneration = UUID().uuidString
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? newGeneration.write(to: generationFileURL, atomically: true, encoding: .utf8)
        return newGeneration
    }

    /// 持っている投稿を返す。無い時と読めない時は nil
    func read() -> ReceivedGutPosts? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(ReceivedGutPosts.self, from: data)
    }

    /// 持っている投稿を捨てる。腸の公開の状態が変わった時に呼ぶ (公開した後の投稿をサーバーに作らせ、公開の投稿に保存させるため)。無い時は何もしない
    /// 世代を新しくしてから捨てる (受け取りの途中の答えが、捨てた後に書き戻さないため)
    func clear() {
        _ = renewGeneration()
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// 今の世代が `generation` (`beginReceiving()` が返した世代) と同じ時だけ、`received` で置き換える。違う時と書けない時は何もしない
    /// (書けない時は、次に開いた時にもう一度サーバーを呼ぶだけのため)
    func write(received: ReceivedGutPosts, generation startedGeneration: String) {
        guard generation() == startedGeneration else { return }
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
        let todayReceived = cache.read().flatMap { $0.receivedDate == today ? $0 : nil }
        if let todayReceived, todayReceived.request == request {
            return todayReceived.posts
        }
        let startedGeneration = cache.beginReceiving()
        if let server, case .posts(let posts)? = try? await server.generateGutPosts(request: request) {
            cache.write(received: ReceivedGutPosts(receivedDate: today, request: request, posts: posts), generation: startedGeneration)
            return posts
        }
        if let todayReceived {
            return todayReceived.posts
        }
        return try await sampleSource.posts()
    }
}
