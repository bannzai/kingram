import Foundation

/// 言語モデルが書いた投稿 1 件。モデルの答えの形 (`functions/src/gut_posts.ts` の schema の posts の 1 件と同じ 4 項目) で、
/// `allowedGutPosts(drafts:bacteria:foods:now:makeID:)` が残してよいものだけを `GutPost` にする。
/// 指示の文に入れる見本の投稿 (gutPostClaudeRequest の samplePosts の 1 件) も同じ 4 項目の形なので、この型で JSON にする
nonisolated struct GutPostDraft: Codable, Equatable, Sendable {
    /// 投稿した菌の名前 (例: ビフィズス菌@意識高い系)
    var authorName: String
    /// @ の後ろ
    var authorHandle: String
    /// 同梱の菌の ID
    var authorBacteriumID: String
    /// 本文
    var text: String
}

/// 指示の文と記録の文から、投稿の下書きを書く言語モデル。本物は `PrivateCloudComputeGutPostWriter`、単体テストは偽物を使う
nonisolated protocol GutPostWriter: Sendable {
    /// `instructions` (書き方の指示) に従い、`prompt` (宿主の今日の記録) を話題にした投稿の下書きを返す。モデルが答えない時は投げる
    func drafts(instructions: String, prompt: String) async throws -> [GutPostDraft]
}

/// 1 回に返す投稿の数の上限 (`functions/src/gut_posts.ts` の MAX_GENERATED_GUT_POSTS と同じ。2 つの道の投稿を同じ条件で比べるため)
nonisolated let maxGeneratedGutPosts = 8

/// 投稿の文の長さの上限 (文字。`functions/src/gut_posts.ts` の MAX_GUT_POST_TEXT_LENGTH と同じ。2 つの道の投稿を同じ条件で比べるため)
nonisolated let maxGutPostTextLength = 140

/// 投稿に含めてはいけない語 (`functions/src/gut_posts.ts` の FORBIDDEN_GUT_POST_WORDS と同じ。`documents/PROJECT.md`「表現の制約」を文字列で見分けられる形にしたものと、菌の個数の単位「匹」(issue #121))。
/// 同梱の食材の名前の中のもの (がんもどきの「がん」等) は数えない (`containsForbiddenGutPostWord(text:authorName:foods:)`)
nonisolated let forbiddenGutPostWords = [
    "治", "予防", "改善", "効く", "効い", "効果", "病", "症", "がん", "癌", "糖尿", "血圧", "血糖", "コレステロール", "肥満", "うつ", "診断",
    "痩せ", "やせ", "ダイエット", "デトックス", "免疫力", "健康に", "便秘", "下痢", "匹",
]

/// `foods` の名前を空白で区切った語のうち、投稿に含めてはいけない語 (`forbiddenGutPostWords`) を含むものを、重なりなく長い順 (同じ長さは UTF-16 の並びの順) に返す
/// (`functions/src/gut_posts.ts` の foodNameWordsContainingForbiddenWord と同じ。例: 同梱の「とうがん 果実 生」の「とうがん」。issue #127)
nonisolated func foodNameWordsContainingForbiddenWord(foods: [Food]) -> [String] {
    // 区切りは gut_posts.ts の split(/\s+/) と同じく空白と改行 (全角の空白を含む)
    Set(foods.flatMap { $0.name.split(whereSeparator: \.isWhitespace).map(String.init) })
        .filter { word in forbiddenGutPostWords.contains { word.utf16.contains($0.utf16) } }
        .sorted { left, right in
            left.utf16.count != right.utf16.count ? left.utf16.count > right.utf16.count : left.utf16.lexicographicallyPrecedes(right.utf16)
        }
}

/// 食材の名前の語の直前にあってよいひらがな (助詞。`functions/src/gut_posts.ts` の PARTICLES_BEFORE_FOOD_NAME と同じ)
nonisolated let particlesBeforeFoodName = Set("はのをがでにともやへ".utf16)

/// `preceding` (語の前に書いた UTF-16 の並び) の後ろに書いた語を、食材の名前と見なしてよいかを返す
/// (`functions/src/gut_posts.ts` の canPrecedeFoodNameWord の /[\s\p{P}\p{S}]$/u と同じ)。最後の字はコードポイントで見る
/// (絵文字 🥣 のようなサロゲートの対を、後ろ半分の 1 単位だけで見ると記号と分からないため)。対になっていないサロゲートは当たらない
nonisolated func canPrecedeFoodNameWord(_ preceding: [UTF16.CodeUnit]) -> Bool {
    guard let last = preceding.last else { return true }
    if particlesBeforeFoodName.contains(last) {
        return true
    }
    guard !UTF16.isLeadSurrogate(last),
        !UTF16.isTrailSurrogate(last) || (preceding.count >= 2 && UTF16.isLeadSurrogate(preceding[preceding.count - 2])),
        let scalar = String(decoding: preceding.suffix(2), as: UTF16.self).unicodeScalars.last
    else { return false }
    // JavaScript の \s は Unicode の White_Space から U+0085 を除き U+FEFF を足したもの
    if (scalar.properties.isWhitespace && scalar != "\u{85}") || scalar == "\u{FEFF}" {
        return true
    }
    switch scalar.properties.generalCategory {
    case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation,
        .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
        return true
    default:
        return false
    }
}

/// `value` の中の `foodNameWord` のうち、直前の字が `canPrecedeFoodNameWord(_:)` に当たるものを空白 1 つに置き換えた並びを返す
/// (`functions/src/gut_posts.ts` の replacingFoodNameWord と同じく、左から重ならずに探す)
nonisolated func replacingFoodNameWord(_ value: [UTF16.CodeUnit], _ foodNameWord: [UTF16.CodeUnit]) -> [UTF16.CodeUnit] {
    var result: [UTF16.CodeUnit] = []
    var rest = value[...]
    while let range = rest.firstRange(of: foodNameWord) {
        result += rest[..<range.lowerBound]
        result += canPrecedeFoodNameWord(result) ? Array(" ".utf16) : foodNameWord
        rest = rest[range.upperBound...]
    }
    return result + rest
}

/// 投稿の本文 `text` か書き手の名前 `authorName` が、投稿に含めてはいけない語 (`forbiddenGutPostWords`) を 1 つでも含むかを返す
/// (`functions/src/gut_posts.ts` の containsForbiddenGutPostWord と同じ条件)。`foods` の名前の語 (`foodNameWordsContainingForbiddenWord(foods:)`) のうち、
/// 行頭・空白・記号・助詞の後に書いたものの中にある禁止する語は数えない
nonisolated func containsForbiddenGutPostWord(text: String, authorName: String, foods: [Food]) -> Bool {
    let foodNameWords = foodNameWordsContainingForbiddenWord(foods: foods)
    return [text, authorName].contains { value in
        // gut_posts.ts の split と includes と同じく UTF-16 の並びで探して置き換える。String の比べ方は文字 (書記素) の単位のため、
        // 「病」の後ろに異体字セレクタ (U+FE0F) が付いた本文を見逃す (2026-12-13 に Xcode 27 の Swift と Node で実測)
        let valueWithoutFoodNames = foodNameWords.reduce(Array(value.utf16)) { replacingFoodNameWord($0, Array($1.utf16)) }
        return forbiddenGutPostWords.contains { valueWithoutFoodNames.contains(Array($0.utf16)) }
    }
}

/// 投稿を書かせる指示の文を返す。`functions/src/gut_posts.ts` の gutPostClaudeRequest の system と同じ文で、菌の一覧は `bacteria`、
/// 見本は `samplePosts` のうち菌の投稿 (bacteriumID のあるもの) を使う。2 つの道を同じ指示で比べるため、文を変える時は gut_posts.ts も同じに変える
nonisolated func gutPostInstructions(bacteria: [Bacterium], samplePosts: [GutPost]) throws -> String {
    let encoder = JSONEncoder()
    // JSON.stringify と同じく / を \/ にしない
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return [
        "あなたは、利用者 (宿主) の腸に住む腸内細菌たちになりきって、SNS に投稿を書く係です。",
        "宿主の今日の記録を話題に、立場の違う菌たちが好き勝手に、短く、くすっと笑える投稿を書いてください。",
        "投稿は 5 件から \(maxGeneratedGutPosts) 件にしてください。1 件の本文は \(maxGutPostTextLength) 文字以内で、改行を入れてもかまいません。",
        "書き手は渡された菌の一覧の中からだけ選び、authorBacteriumID にその ID を入れてください。authorName は菌の名前に @ や括弧で立場を足したもの、authorHandle は英小文字・数字・_ だけの短い名前にしてください。",
        "書き方は見本の投稿に合わせてください。句読点はなるべく使わず、改行と空白で区切ってください。",
        "次のことは書かないでください: 病名、宿主の体への効果の断定、病気の予防や体調の改善の断定、腸の状態を測ったように見える言い方、アドバイス。",
        "記録の stool.departedCount は、その日のお通じで腸から外へ旅立った菌の数の合計です。お通じの回数ではありません。stool が null の日はお通じがありませんでした。",
        "菌の数 (何匹か) は書かないでください。旅立った菌の数が記録にあっても、数ではなく様子で書いてください。",
        "菌の一覧 (ID と名前):\n" + bacteria.map { "\($0.id) \($0.name)" }.joined(separator: "\n"),
        "見本の投稿:\n"
            + String(
                decoding: try encoder.encode(
                    samplePosts.compactMap { post in
                        post.author.bacteriumID.map { GutPostDraft(authorName: post.author.name, authorHandle: post.author.handle, authorBacteriumID: $0, text: post.text) }
                    }),
                as: UTF8.self),
    ].joined(separator: "\n")
}

/// 宿主の今日の記録 `request` を、モデルに渡す文にする (`functions/src/gut_posts.ts` の gutPostClaudeRequest の content のうち、その日の 1 回目の生成で渡す文と同じ形。
/// 2 回目からの生成で足す話題の文は、前の投稿と入れ替えるこの道には要らないため入れない)
nonisolated func gutPostPrompt(request: GutPostRequest) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return "宿主の今日の記録:\n" + String(decoding: try encoder.encode(request), as: UTF8.self)
}

/// `drafts` から残してよい投稿だけを答えの順で `GutPost` にして返す (多くても `maxGeneratedGutPosts` 件)。`functions/src/gut_posts.ts` の keepAllowedGutPosts と同じ条件で捨てる:
/// 書き手の菌の ID が `bacteria` に無い、禁止する語を含む (`foods` の名前の中のものは数えない)、名前・本文が空か長すぎる、@ の後ろの形が違う。
/// 日時は答えの順に `now` から 1 分ずつ前にする (タイムラインを答えの順のまま新しい順に並べるため)。ID は `makeID` で作る
nonisolated func allowedGutPosts(drafts: [GutPostDraft], bacteria: [Bacterium], foods: [Food], now: Date, makeID: () -> UUID = { UUID() }) -> [GutPost] {
    let knownBacteriumIDs = Set(bacteria.map(\.id))
    return
        drafts
        .filter { draft in
            // 名前の 40 文字と @ の後ろの 30 文字は keepAllowedGutPosts と同じ上限 (見本の一番長いものの倍より長い)。
            // 長さは JavaScript の String.length と同じく UTF-16 の単位で数える (絵文字を含む投稿で 2 つの道の判定を揃えるため)
            !draft.authorName.isEmpty && draft.authorName.utf16.count <= 40
                && draft.authorHandle.wholeMatch(of: /[a-z0-9_]{1,30}/) != nil
                && knownBacteriumIDs.contains(draft.authorBacteriumID)
                && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && draft.text.utf16.count <= maxGutPostTextLength
                && !containsForbiddenGutPostWord(text: draft.text, authorName: draft.authorName, foods: foods)
        }
        .prefix(maxGeneratedGutPosts)
        .enumerated()
        .map { index, draft in
            GutPost(
                id: makeID(),
                author: GutPostAuthor(name: draft.authorName, handle: draft.authorHandle, bacteriumID: draft.authorBacteriumID),
                text: draft.text,
                postedDateTime: now.addingTimeInterval(-Double(index) * 60))
        }
}

/// 投稿を書く言語モデルを使えない理由
nonisolated enum GutPostWriterError: Error, Equatable {
    /// このビルド・この端末では投稿を書くモデルを使えない (Xcode 27 より前の SDK でビルドした・iOS 27 より前の端末)
    case unavailable
}

/// 端末から言語モデル (`writer`) に自分の腸の投稿を書いてもらう `GutPostSource` (issue #98。開発者メニューで Private Cloud Compute を選んだ時だけ使う)。
/// サーバーを呼ばず、受け取った投稿を `GutPostCache` に置かない (開くたびにモデルを呼ぶ。開発用のビルドで 2 つの道の投稿を読み比べるためのもの)。
/// モデルが答えない時と `writer` が nil の時は投げ、画面は失敗の表示を出す (見本で隠すと、モデルが動いていないことに気づけないため)
struct LanguageModelGutPostSource: GutPostSource {
    /// 投稿を書くモデル。このビルド・端末で使えない時は nil
    var writer: (any GutPostWriter)?
    /// 書き手にしてよい菌の一覧 (同梱の Master.json の菌)
    var bacteria: [Bacterium]
    /// 投稿の中の名前を禁止する語に数えない食材の一覧 (同梱の Master.json の食材)
    var foods: [Food]
    /// 書き方の見本 (同梱の SampleGutPosts.json)
    var samplePosts: [GutPost]
    /// 今の時刻
    var now: () -> Date = { Date() }

    /// `request` を話題にモデルが書いた投稿のうち、残してよいものを新しい順に返す。受け取った投稿を置かないため、`isPulled` にかかわらず毎回モデルに書かせ、前の投稿と入れ替える
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        guard let writer else { throw GutPostWriterError.unavailable }
        return allowedGutPosts(
            drafts: try await writer.drafts(instructions: try gutPostInstructions(bacteria: bacteria, samplePosts: samplePosts), prompt: try gutPostPrompt(request: request)),
            bacteria: bacteria,
            foods: foods,
            now: now())
    }
}
