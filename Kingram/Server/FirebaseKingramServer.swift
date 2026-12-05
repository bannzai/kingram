import FirebaseAuth
import FirebaseFunctions
import Foundation

/// Firebase Functions の callable を呼ぶ `KingramServer`。呼ぶ前に匿名ログインを済ませる (ログインしていない呼び出しは Functions が断る)。
struct FirebaseKingramServer: KingramServer {
    /// Functions の置き場所。`functions/src/index.ts` の setGlobalOptions の region と同じ
    private let functions = Functions.functions(region: "asia-northeast1")

    /// 写真の解析の依頼の JSON の形
    private nonisolated struct MealPhotoRequest: Encodable, Sendable {
        /// 写真の JPEG の base64
        var imageBase64: String
    }

    /// 通報の依頼の JSON の形
    private nonisolated struct ReportRequest: Encodable, Sendable {
        /// 通報する相手のフォローの ID
        var followCode: String
        /// 通報する投稿の ID
        var postID: String
    }

    /// 写真の解析の答えの JSON の形
    private nonisolated struct MealPhotoResponse: Decodable, Sendable {
        /// "ok" か "limitReached"
        var status: String
        /// status が "ok" の時の食材の ID
        var foodIDs: [String]?
    }

    /// 投稿の生成の答えの JSON の形
    private nonisolated struct GutPostResponse: Decodable, Sendable {
        /// 投稿 1 件の JSON の形 (`functions/src/gut_posts.ts` の GeneratedGutPost)
        nonisolated struct Post: Decodable, Sendable {
            /// 投稿の ID (UUID の文字列)
            var id: String
            /// 投稿した菌の名前
            var authorName: String
            /// @ の後ろ
            var authorHandle: String
            /// 同梱の菌の ID
            var authorBacteriumID: String
            /// 本文
            var text: String
            /// 投稿した日時
            var postedDateTime: Date
        }

        /// "ok" か "limitReached"
        var status: String
        /// status が "ok" の時の投稿
        var posts: [Post]?
    }

    /// `jpegData` を base64 で送り、写っている食材の ID を受け取る
    func analyzeMealPhoto(jpegData: Data) async throws -> MealPhotoAnswer {
        let response: MealPhotoResponse = try await call(name: "analyzeMealPhoto", request: MealPhotoRequest(imageBase64: jpegData.base64EncodedString()))
        return response.status == "limitReached" ? .limitReached : .foodIDs(response.foodIDs ?? [])
    }

    /// `request` を送り、作られた投稿を受け取る。ID が UUID でない投稿は捨てる
    func generateGutPosts(request: GutPostRequest) async throws -> GutPostAnswer {
        let response: GutPostResponse = try await call(name: "generateGutPosts", request: request)
        guard response.status != "limitReached" else { return .limitReached }
        return .posts(
            (response.posts ?? []).compactMap { post in
                UUID(uuidString: post.id).map { id in
                    GutPost(
                        id: id,
                        author: GutPostAuthor(name: post.authorName, handle: post.authorHandle, bacteriumID: post.authorBacteriumID),
                        text: post.text,
                        postedDateTime: post.postedDateTime)
                }
            })
    }

    /// 自分の腸の公開の状態を受け取る
    func fetchMyPublicGut() async throws -> MyPublicGut {
        try await call(name: "fetchMyPublicGut", request: EmptyMessage())
    }

    /// 自分の腸を公開し、フォローの ID を受け取る
    func publishGut() async throws -> MyPublicGut {
        try await call(name: "publishGut", request: EmptyMessage())
    }

    /// 自分の腸の公開をやめる
    func unpublishGut() async throws {
        try await callWithoutAnswer(name: "unpublishGut", request: EmptyMessage())
    }

    /// 旅立った菌の数だけを送り、公開中ならお通じの知らせを足してもらう
    func noticeStool(departedCount: Int) async throws {
        try await callWithoutAnswer(name: "noticeStool", request: GutPostRequest.Stool(departedCount: departedCount))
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

    /// 自分のデータを全部消す
    func deleteMyData() async throws {
        try await callWithoutAnswer(name: "deleteMyData", request: EmptyMessage())
    }

    /// 匿名ログインを済ませてから callable の `name` を `request` で呼び、答えを `Response` として読む。
    /// Functions が `not-found`・`invalid-argument` で断った時は `KingramServerError` に読み替えて投げる
    private func call<Request: Encodable & Sendable, Response: Decodable & Sendable>(name: String, request: Request) async throws -> Response {
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
        do {
            return try await functions.httpsCallable(name, requestAs: Request.self, responseAs: Response.self, decoder: kingramServerDataDecoder()).call(request)
        } catch let error as NSError where error.domain == FunctionsErrorDomain {
            switch FunctionsErrorCode(rawValue: error.code) {
            case .notFound: throw KingramServerError.notFound
            case .invalidArgument: throw KingramServerError.invalidArgument
            default: throw error
            }
        }
    }

    /// 答えを読まない callable を呼ぶ (Functions は空のオブジェクトを返す)
    private func callWithoutAnswer<Request: Encodable & Sendable>(name: String, request: Request) async throws {
        let _: EmptyMessage = try await call(name: name, request: request)
    }
}

/// 中身の無い依頼と答え (`{}`)。
nonisolated struct EmptyMessage: Codable, Sendable {}

/// フォローの ID だけの依頼。
nonisolated struct FollowCodeRequest: Codable, Sendable {
    /// フォローの ID
    var followCode: String
}

/// Functions の答えを読む decoder を作る。日時は Functions が返す ISO 8601 (ミリ秒つき。`Date.toISOString()`) で読む
nonisolated func kingramServerDataDecoder() -> FirebaseDataDecoder {
    let decoder = FirebaseDataDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "ISO 8601 の日時ではない: \(text)"))
        }
        return date
    }
    return decoder
}
