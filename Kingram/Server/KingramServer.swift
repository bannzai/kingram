import Foundation

/// きんぐらむのサーバー (Firebase Functions の callable。`functions/src/index.ts`)。アプリは Firestore を直接読み書きせず、これだけを呼ぶ。
/// 本番は `FirebaseKingramServer`、UI テストは `UITestKingramServer` (DEBUG ビルドだけ) を使う。
protocol KingramServer {
    #if DEVELOPER_MENU
        /// その日の記録の一部から、菌たちの投稿を Claude に作ってもらう (`generateGutPosts`)。`previousGenerationCount` はその日に既に作ってもらった回数で、サーバーは回数ごとに違う話題で書かせる (issue #105)。
        /// 開発者メニューで Claude の道を選んだ時だけ呼ぶ。App Store で配るビルドには入れない (issue #147)
        func generateGutPosts(request: GutPostRequest, previousGenerationCount: Int) async throws -> GutPostAnswer
    #endif
    /// 腸を公開している間に端末が作った投稿 `posts` を送り、公開の投稿に保存してもらう (`submitGutPosts`。issue #147)。サーバーが保存した数を返す
    func submitGutPosts(posts: [GutPostDraft]) async throws -> Int
    /// 自分の腸の公開の状態を返す (`fetchMyPublicGut`)
    func fetchMyPublicGut() async throws -> MyPublicGut
    /// 自分の腸を公開し、フォローの ID を返す (`publishGut`)
    func publishGut() async throws -> MyPublicGut
    /// 公開中の自分の腸のフォローの ID を `followCode` に変え、変えた後の状態を返す (`changeFollowCode`。issue #90)
    func changeFollowCode(followCode: String) async throws -> MyPublicGut
    /// 自分の腸の公開をやめる (`unpublishGut`)
    func unpublishGut() async throws
    /// 公開中なら、うんちの知らせを足す (`noticeStool`)。送るのは旅立った菌の数 `departedCount` と、利用者が形も知らせると決めた時だけうんちの形 `form` (nil の時は送らない。issue #154)
    func noticeStool(departedCount: Int, form: StoolForm?) async throws
    /// フォローの ID の人をフォローする (`followGut`)
    func followGut(followCode: String) async throws
    /// フォローの ID の人のフォローをやめる (`unfollowGut`)
    func unfollowGut(followCode: String) async throws
    /// フォローの ID の人をブロックする (`blockGut`)
    func blockGut(followCode: String) async throws
    /// フォローの ID の人の投稿を通報する (`reportGut`)
    func reportGut(followCode: String, postID: String) async throws
    /// フォロー中の投稿と、期限の内側のうんちの知らせを返す (`fetchFollowingFeed`)
    func fetchFollowingFeed() async throws -> FollowingFeed
    /// フォローしている人のフォローの ID と、期限の内側のうんちの知らせだけを返す (`fetchFollowingStoolNotices`)。投稿を読まないため、アプリが前に出た時に使う (issue #154)
    func fetchFollowingStoolNotices() async throws -> FollowingStoolNotices
    /// 自分のデータを全部消す (`deleteMyData`)
    func deleteMyData() async throws
}

#if DEVELOPER_MENU
    /// `generateGutPosts` の答え (`functions/src/gut_posts.ts` の GutPostResult)。
    enum GutPostAnswer {
        /// AI が作った投稿 (新しい順)
        case posts([GutPost])
        /// 今日は AI の呼び出しの上限に達したか、止める切り替えが入っている
        case limitReached
    }
#endif

/// 投稿を作るモデル (Private Cloud Compute か、開発者メニューで選んだ時の `generateGutPosts`) に送る、その日の記録の一部 (`functions/src/gut_posts.ts` の GutPostRequest)。
/// 送る情報は owner の決定 (issue #21) のとおりで、うんちの形と実感はこの型に置き場が無く送らない。
nonisolated struct GutPostRequest: Codable, Equatable, Sendable {
    /// 食べたもの 1 件
    nonisolated struct Meal: Codable, Equatable, Sendable {
        /// 食材の名前
        var foodName: String
        /// 量 (g)。入れていない時は nil (JSON では null)
        var grams: Double?

        /// grams が nil の時も `"grams": null` を書く (Functions が項目の有無ではなく null で量が無いことを読むため)
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(foodName, forKey: .foodName)
            try container.encode(grams, forKey: .grams)
        }
    }

    /// うんちがあった日の、旅立った菌の数
    nonisolated struct Stool: Codable, Equatable, Sendable {
        /// 旅立った菌の数
        var departedCount: Int
    }

    /// 食べたもの
    var meals: [Meal]
    /// 歩いた分数の合計
    var walkMinutes: Int
    /// うんちがあった時だけ。無い日は nil (JSON では null)
    var stool: Stool?

    /// stool が nil の時も `"stool": null` を書く (Functions が null でうんちの無い日を読むため)
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(meals, forKey: .meals)
        try container.encode(walkMinutes, forKey: .walkMinutes)
        try container.encode(stool, forKey: .stool)
    }
}

/// 自分の腸の公開の状態 (`functions/src/public_gut.ts` の MyPublicGut)。
nonisolated struct MyPublicGut: Codable, Equatable, Sendable {
    /// 公開していればフォローの ID、していなければ nil
    var followCode: String?
}

/// フォロー中の画面に出すもの (`functions/src/public_gut.ts` の FollowingFeed)。
nonisolated struct FollowingFeed: Decodable, Equatable, Sendable {
    /// フォロー中の投稿 1 件 (`functions/src/public_gut.ts` の FollowingGutPost)。誰の腸かの名前は持たない
    nonisolated struct Post: Decodable, Equatable, Identifiable, Sendable {
        /// 投稿の ID
        var id: String
        /// 投稿した人のフォローの ID。通報・ブロックに使い、画面には出さない
        var followCode: String
        /// 投稿した菌の名前
        var authorName: String
        /// 同梱の菌の ID
        var authorBacteriumID: String
        /// 本文
        var text: String
        /// 投稿した日時
        var postedDateTime: Date

        /// JSON のキー (Functions の FollowingGutPost のプロパティ名)。`init(from:)` を自分で書くため、合成されない分を書く
        nonisolated enum CodingKeys: String, CodingKey {
            case id, followCode, authorName, authorBacteriumID, text, postedDateTime
        }
    }

    /// うんちの知らせ 1 件 (`functions/src/public_gut.ts` の FollowingStoolNotice)
    nonisolated struct StoolNotice: Decodable, Equatable, Identifiable, Sendable {
        /// 知らせの ID
        var id: String
        /// 旅立った菌の数
        var departedCount: Int
        /// 知らせた日時
        var noticedDateTime: Date
        /// うんちの形。知らせた人が形も知らせると決めた時だけ持つ。決めていない時・形を送らない前の版のアプリの知らせは nil (issue #154)
        var form: StoolForm?

        /// JSON のキー (Functions の FollowingStoolNotice のプロパティ名)。`init(from:)` を自分で書くため、合成されない分を書く
        nonisolated enum CodingKeys: String, CodingKey {
            case id, departedCount, noticedDateTime, form
        }
    }

    /// フォローしている人のフォローの ID
    var followCodes: [String]
    /// フォローしている人の投稿 (新しい順)
    var posts: [Post]
    /// 期限の内側のうんちの知らせ (新しい順)
    var stoolNotices: [StoolNotice]
}

/// フォローしている人と、うんちの知らせだけ (`functions/src/public_gut.ts` の FollowingStoolNotices。FollowingFeed から投稿を除いた形)。
nonisolated struct FollowingStoolNotices: Decodable, Equatable, Sendable {
    /// フォローしている人のフォローの ID
    var followCodes: [String]
    /// 期限の内側のうんちの知らせ (新しい順)
    var stoolNotices: [FollowingFeed.StoolNotice]
}

/// Functions の答えの日時の文字列 (`Date.toISOString()` の ISO 8601。ミリ秒つき) を読む。読めない時は nil
nonisolated func kingramServerDateTime(text: String) -> Date? {
    try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
}

/// `container` の `key` の日時の文字列を `kingramServerDateTime(text:)` で読む。読めない時は DecodingError を投げる。
/// Firebase の callable の decoder (FirebaseDataDecoder) の日時の読み方に頼らず、Functions が返す文字列の形をここで決めるため
nonisolated func decodeKingramServerDateTime<Key: CodingKey>(container: KeyedDecodingContainer<Key>, key: Key) throws -> Date {
    let text = try container.decode(String.self, forKey: key)
    guard let date = kingramServerDateTime(text: text) else {
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "ISO 8601 の日時ではない: \(text)")
    }
    return date
}

extension FollowingFeed.Post {
    /// Functions の答えから読む。日時は ISO 8601 の文字列で読む。memberwise init を残すため extension に書く
    nonisolated init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            followCode: try container.decode(String.self, forKey: .followCode),
            authorName: try container.decode(String.self, forKey: .authorName),
            authorBacteriumID: try container.decode(String.self, forKey: .authorBacteriumID),
            text: try container.decode(String.self, forKey: .text),
            postedDateTime: try decodeKingramServerDateTime(container: container, key: .postedDateTime))
    }
}

extension FollowingFeed.StoolNotice {
    /// Functions の答えから読む。日時は ISO 8601 の文字列で読む。memberwise init を残すため extension に書く
    nonisolated init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            departedCount: try container.decode(Int.self, forKey: .departedCount),
            noticedDateTime: try decodeKingramServerDateTime(container: container, key: .noticedDateTime),
            // 知らない形 (このアプリより新しい版が足した形) は形の無い知らせとして読む: 知らせ自体は出すため
            form: try container.decodeIfPresent(String.self, forKey: .form).flatMap(StoolForm.init(rawValue:)))
    }
}

/// サーバーが断った理由のうち、画面の出し分けに使うもの。
enum KingramServerError: Error, Equatable {
    /// フォローの ID の人が見つからない (`not-found`)
    case notFound
    /// 入れた値が正しくない (`invalid-argument`。自分の ID・形の違う ID)
    case invalidArgument
    /// 選んだフォローの ID をほかの人が使っている (`already-exists`)
    case alreadyExists
    /// 上限に達した (`resource-exhausted`)。ID を変える操作では 1 回の公開で持てるフォローの ID の数を使い切った、
    /// フォローする操作ではフォローできる人の数の上限 (`functions/src/public_gut.ts` の MAX_FOLLOWINGS) までもうフォローしている、
    /// 通報する操作ではその日 (日本時間) の通報の数の上限 (`functions/src/public_gut.ts` の DAILY_REPORT_LIMIT) に達した (issue #154)
    case resourceExhausted
}

/// フォローできる人の数の上限 (`functions/src/public_gut.ts` の MAX_FOLLOWINGS) まで、もうフォローしている時に出す文。数はサーバーの上限と同じにする
let followingLimitReachedMessage = "フォローできるのは 5 人までです"

/// Functions の callable が投げたエラーを、画面の出し分けに使う形に読み替える。`functionsErrorDomain` (Firebase の Functions の SDK のエラーの domain) の
/// `not-found` (5)・`invalid-argument` (3)・`already-exists` (6)・`resource-exhausted` (8) は `KingramServerError` にし、それ以外はそのまま返す。番号は gRPC の status の番号で、SDK の FunctionsErrorCode と同じ
nonisolated func kingramServerError(error: NSError, functionsErrorDomain: String) -> any Error {
    guard error.domain == functionsErrorDomain else { return error }
    switch error.code {
    // 5: gRPC の NOT_FOUND
    case 5: return KingramServerError.notFound
    // 3: gRPC の INVALID_ARGUMENT
    case 3: return KingramServerError.invalidArgument
    // 6: gRPC の ALREADY_EXISTS
    case 6: return KingramServerError.alreadyExists
    // 8: gRPC の RESOURCE_EXHAUSTED
    case 8: return KingramServerError.resourceExhausted
    default: return error
    }
}

/// `followCode` がフォローの ID の形 (英大文字と数字の 4〜12 文字) か。Functions の `normalizeFollowCode` と同じ形で、送る前に押せるかを決めるためだけに使う (受け付けるかはサーバーが決める)
/// 文字 (Character) ではなく Unicode のスカラー値で数えて比べる: Character の範囲の比較は、英大文字か数字に結合文字が付いた 1 文字 (キーキャップの 1️⃣・B̈) も範囲に入れるため
func isFollowCodeShape(followCode: String) -> Bool {
    (4...12).contains(followCode.unicodeScalars.count) && followCode.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
}

/// 招待のリンクの URL を作る (`kingram://follow?code=<フォローの ID>`)。URL スキームは Kingram-Info.plist に登録する
func followInvitationURL(followCode: String) -> URL? {
    var components = URLComponents()
    components.scheme = "kingram"
    components.host = "follow"
    components.queryItems = [URLQueryItem(name: "code", value: followCode)]
    return components.url
}

/// 招待のリンクの URL からフォローの ID を取り出す。招待のリンクでない URL は nil
func followCode(invitationURL: URL) -> String? {
    guard invitationURL.scheme == "kingram", invitationURL.host() == "follow" else { return nil }
    return URLComponents(url: invitationURL, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value
}
