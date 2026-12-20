import FirebaseFunctions
import Foundation

/// Firebase Functions の callable を呼ぶ `KingramServer`。呼ぶ前に匿名ログインを済ませる (ログインしていない呼び出しは Functions が断る)。
struct FirebaseKingramServer: KingramServer {
    /// 呼ぶ前に済ませる匿名ログイン。起動時のログインと同じもの (`makeAnonymousSignIn()`) を渡し、ログインを 1 本にまとめる
    let anonymousSignIn: SharedSignIn
    /// Functions の置き場所。`functions/src/index.ts` の setGlobalOptions の region と同じ
    private let functions = Functions.functions(region: "asia-northeast1")

    /// 通報の依頼の JSON の形
    private nonisolated struct ReportRequest: Encodable, Sendable {
        /// 通報する相手のフォローの ID
        var followCode: String
        /// 通報する投稿の ID
        var postID: String
    }

    /// 端末が作った投稿を送る依頼の JSON の形 (`functions/src/public_gut.ts` の submitGutPosts の data)
    private nonisolated struct SubmitGutPostsRequest: Encodable, Sendable {
        /// 送る投稿
        var posts: [GutPostDraft]
    }

    /// 端末が作った投稿を送った答えの JSON の形 (`functions/src/public_gut.ts` の SubmittedGutPostsResult)
    private nonisolated struct SubmitGutPostsResponse: Decodable, Sendable {
        /// 公開の投稿に保存した数
        var savedCount: Int
    }

    /// `posts` を送り、サーバーが公開の投稿に保存した数を受け取る
    func submitGutPosts(posts: [GutPostDraft]) async throws -> Int {
        try await (call(name: "submitGutPosts", request: SubmitGutPostsRequest(posts: posts)) as SubmitGutPostsResponse).savedCount
    }

    /// 自分の腸の公開の状態を受け取る
    func fetchMyPublicGut() async throws -> MyPublicGut {
        try await call(name: "fetchMyPublicGut", request: EmptyMessage())
    }

    /// 自分の腸を公開し、フォローの ID を受け取る
    func publishGut() async throws -> MyPublicGut {
        try await call(name: "publishGut", request: EmptyMessage())
    }

    /// 公開中の自分の腸のフォローの ID を変える
    func changeFollowCode(followCode: String) async throws -> MyPublicGut {
        try await call(name: "changeFollowCode", request: FollowCodeRequest(followCode: followCode))
    }

    /// 自分の腸の公開をやめる
    func unpublishGut() async throws {
        try await callWithoutAnswer(name: "unpublishGut", request: EmptyMessage())
    }

    /// 旅立った菌の数と、渡された時だけうんちの形を送り、公開中ならうんちの知らせを足してもらう
    func noticeStool(departedCount: Int, form: StoolForm?) async throws {
        try await callWithoutAnswer(name: "noticeStool", request: StoolNoticeRequest(departedCount: departedCount, form: form))
    }

    /// フォローの ID の人をフォローする
    func followGut(followCode: String) async throws {
        try await callWithoutAnswer(name: "followGut", request: FollowCodeRequest(followCode: followCode))
    }

    /// フォローの ID の人のフォローをやめる
    func unfollowGut(followCode: String) async throws {
        try await callWithoutAnswer(name: "unfollowGut", request: FollowCodeRequest(followCode: followCode))
    }

    /// フォローの ID の人をブロックする
    func blockGut(followCode: String) async throws {
        try await callWithoutAnswer(name: "blockGut", request: FollowCodeRequest(followCode: followCode))
    }

    /// フォローの ID の人の投稿を通報する
    func reportGut(followCode: String, postID: String) async throws {
        try await callWithoutAnswer(name: "reportGut", request: ReportRequest(followCode: followCode, postID: postID))
    }

    /// フォロー中の投稿と知らせを受け取る
    func fetchFollowingFeed() async throws -> FollowingFeed {
        try await call(name: "fetchFollowingFeed", request: EmptyMessage())
    }

    /// フォローしている人とうんちの知らせだけを受け取る
    func fetchFollowingStoolNotices() async throws -> FollowingStoolNotices {
        try await call(name: "fetchFollowingStoolNotices", request: EmptyMessage())
    }

    /// 自分のデータを全部消す
    func deleteMyData() async throws {
        try await callWithoutAnswer(name: "deleteMyData", request: EmptyMessage())
    }

    /// 匿名ログインを済ませてから callable の `name` を `request` で呼び、答えを `Response` として読む。
    /// Functions が `not-found`・`invalid-argument`・`already-exists`・`resource-exhausted` で断った時は `KingramServerError` に読み替えて投げる
    private func call<Request: Encodable & Sendable, Response: Decodable & Sendable>(name: String, request: Request) async throws -> Response {
        try await anonymousSignIn.signInIfNeeded()
        do {
            return try await functions.httpsCallable(name, requestAs: Request.self, responseAs: Response.self).call(request)
        } catch {
            throw kingramServerError(error: error as NSError, functionsErrorDomain: FunctionsErrorDomain)
        }
    }

    /// 答えを読まない callable を呼ぶ (Functions は空のオブジェクトを返す)
    private func callWithoutAnswer<Request: Encodable & Sendable>(name: String, request: Request) async throws {
        let _: EmptyMessage = try await call(name: name, request: request)
    }
}

/// 中身の無い依頼と答え (`{}`)。
nonisolated struct EmptyMessage: Codable, Sendable {}

/// うんちの知らせの依頼 (`functions/src/public_gut.ts` の noticeStool が読む data)。
nonisolated struct StoolNoticeRequest: Encodable, Sendable {
    /// 旅立った菌の数
    var departedCount: Int
    /// うんちの形。nil の時はキーごと送らない (合成した Encodable は nil を書かない。サーバーは無いキーを形の無い知らせとして保存する)
    var form: StoolForm?
}

/// フォローの ID だけの依頼。
nonisolated struct FollowCodeRequest: Codable, Sendable {
    /// フォローの ID
    var followCode: String
}
