import Foundation
import Testing

@testable import Kingram

/// 答えを決めておき、渡された指示の文と記録の文を覚える `GutPostWriter`。本物のモデル (Private Cloud Compute) の代わりに使う
nonisolated final class FakeGutPostWriter: GutPostWriter, @unchecked Sendable {
    /// 返す下書き。nil の時は失敗する
    let answer: [GutPostDraft]?
    /// 渡された指示の文と記録の文 (呼ばれた順)
    private(set) var receivedArguments: [(instructions: String, prompt: String)] = []

    /// モデルが答えなかった失敗
    struct Failure: Error {}

    /// `answer` を返す偽物を作る。class には memberwise init が無いため書く (渡された引数を覚えるため class にしている)
    init(answer: [GutPostDraft]?) {
        self.answer = answer
    }

    /// 引数を覚えて、決めておいた下書きを返すか失敗する
    func drafts(instructions: String, prompt: String) async throws -> [GutPostDraft] {
        receivedArguments.append((instructions, prompt))
        guard let answer else { throw Failure() }
        return answer
    }
}

/// 開発者メニューで投稿を作るモデルを選ぶ処理と、言語モデルに投稿を書かせる `LanguageModelGutPostSource` のテスト (issue #98)。
struct LanguageModelGutPostSourceTests {
    /// 同梱の菌の一覧
    let bacteria: [Bacterium]
    /// 同梱の食材の一覧
    let foods: [Food]
    /// 同梱の見本の投稿
    let samplePosts: [GutPost]
    /// 投稿の時刻の基準
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// 同梱の Master.json と SampleGutPosts.json を読む。読めない時は投げ、全てのテストが失敗する
    init() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        bacteria = master.bacteria
        foods = master.foods
        samplePosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
    }

    /// 残してよい下書き。書き手はビフィズス菌
    func validDraft(text: String = "ごぼう来た\nうれしい") -> GutPostDraft {
        GutPostDraft(authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido_01", authorBacteriumID: "bacterium:genus:bifidobacterium", text: text)
    }

    /// `writer` で書かせる source
    func source(writer: (any GutPostWriter)?) -> LanguageModelGutPostSource {
        LanguageModelGutPostSource(writer: writer, bacteria: bacteria, foods: foods, samplePosts: samplePosts, now: { [now] in now })
    }

    /// App Store で配るビルド (開発者メニューが無い) は、保存してある値を見ずにサーバーで作る。App Store で配るビルドの動きが変わらないことを確かめる
    @Test func buildWithoutDeveloperMenuAlwaysUsesServer() {
        for savedRawValue in [nil, "server", "privateCloudCompute", "unknown"] {
            #expect(selectedGutPostModel(savedRawValue: savedRawValue, hasDeveloperMenu: false) == .server)
        }
    }

    /// 開発者メニューのあるビルドは、保存した値のモデルを使い、選んでいない時と知らない値の時はサーバーで作る
    @Test func buildWithDeveloperMenuUsesSavedModel() {
        #expect(selectedGutPostModel(savedRawValue: "privateCloudCompute", hasDeveloperMenu: true) == .privateCloudCompute)
        #expect(selectedGutPostModel(savedRawValue: "server", hasDeveloperMenu: true) == .server)
        #expect(selectedGutPostModel(savedRawValue: nil, hasDeveloperMenu: true) == .server)
        #expect(selectedGutPostModel(savedRawValue: "unknown", hasDeveloperMenu: true) == .server)
    }

    /// モデルには、菌の一覧と見本を含む指示の文と、サーバーへ送るのと同じ JSON の記録を渡す。お通じの無い日は stool を null で書く
    @Test func writerReceivesInstructionsAndRequestJSON() async throws {
        let writer = FakeGutPostWriter(answer: [validDraft()])
        _ = try await source(writer: writer).posts(
            request: GutPostRequest(meals: [GutPostRequest.Meal(foodName: "納豆", grams: 50), GutPostRequest.Meal(foodName: "ごぼう", grams: nil)], walkMinutes: 30, stool: nil), isPulled: false)
        let arguments = try #require(writer.receivedArguments.first)
        #expect(writer.receivedArguments.count == 1)
        #expect(
            try promptRecord(prompt: arguments.prompt)
                == ["meals": [["foodName": "納豆", "grams": 50], ["foodName": "ごぼう", "grams": NSNull()]], "walkMinutes": 30, "stool": NSNull()] as NSDictionary)
        for bacterium in bacteria {
            #expect(arguments.instructions.contains("\n\(bacterium.id) \(bacterium.name)"))
        }
        #expect(arguments.instructions.contains(try #require(samplePosts.first { $0.author.bacteriumID != nil }).text.replacingOccurrences(of: "\n", with: "\\n")))
        #expect(arguments.instructions.contains("投稿は 5 件から 8 件にしてください。1 件の本文は 140 文字以内"))
        // 菌でない投稿者 (腸内ニュース速報など) の見本は渡さない (gut_posts.ts と同じ)
        for post in samplePosts where post.author.bacteriumID == nil {
            #expect(!arguments.instructions.contains(post.author.handle))
        }
    }

    /// お通じのある日は、旅立った菌の数を送る
    @Test func promptIncludesDepartedCount() throws {
        #expect(
            try promptRecord(prompt: gutPostPrompt(request: GutPostRequest(meals: [], walkMinutes: 0, stool: GutPostRequest.Stool(departedCount: 12))))
                == ["meals": [], "walkMinutes": 0, "stool": ["departedCount": 12]] as NSDictionary)
    }

    /// 記録の文 `prompt` が「宿主の今日の記録:」の行で始まることを確かめ、続く JSON を辞書にして返す (JSON の項目の順は JSONEncoder が決めるため、辞書で比べる)
    func promptRecord(prompt: String) throws -> NSDictionary {
        let header = "宿主の今日の記録:\n"
        #expect(prompt.hasPrefix(header))
        return try #require(JSONSerialization.jsonObject(with: Data(prompt.dropFirst(header.count).utf8)) as? NSDictionary)
    }

    /// 残した投稿は、書き手の菌と本文をそのまま持ち、答えの順に今から 1 分ずつ前の時刻になる
    @Test func keptPostsKeepAuthorAndOrder() async throws {
        let posts = try await source(writer: FakeGutPostWriter(answer: [validDraft(text: "1 件目"), validDraft(text: "2 件目")])).posts(
            request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), isPulled: false)
        #expect(posts.map(\.text) == ["1 件目", "2 件目"])
        #expect(posts.map(\.postedDateTime) == [now, now.addingTimeInterval(-60)])
        #expect(posts.first?.author.name == "ビフィズス菌@意識高い系")
        #expect(posts.first?.author.handle == "bifido_01")
        #expect(posts.first?.author.bacteriumID == "bacterium:genus:bifidobacterium")
        #expect(Set(posts.map(\.id)).count == 2)
    }

    /// 書き手の菌が一覧に無い・禁止する語を含む・名前や本文が空か長すぎる・@ の後ろの形が違う下書きは捨て、ちょうど上限の長さは残す
    @Test func dropsDraftsThatBreakRules() {
        let valid = validDraft()
        // 上限ちょうど (本文 140 文字・名前 40 文字・handle 30 文字) と handle の下限 1 文字は残す
        let kept = [
            valid,
            validDraft(text: String(repeating: "あ", count: 140)),
            GutPostDraft(authorName: String(repeating: "菌", count: 40), authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: "名前 40 文字"),
            GutPostDraft(authorName: valid.authorName, authorHandle: String(repeating: "a", count: 30), authorBacteriumID: valid.authorBacteriumID, text: "handle 30 文字"),
            GutPostDraft(authorName: valid.authorName, authorHandle: "a", authorBacteriumID: valid.authorBacteriumID, text: "handle 1 文字"),
            // 「匹」に形の似た字は残す (issue #121)
            validDraft(text: "引き続き 発酵"),
        ]
        #expect(
            allowedGutPosts(
                drafts: [
                    GutPostDraft(authorName: valid.authorName, authorHandle: valid.authorHandle, authorBacteriumID: "bacterium:genus:unknown", text: valid.text),
                    validDraft(text: "便秘ぎみ"),
                    // 菌の個数は書かせない (issue #121)
                    validDraft(text: "お通じで 12 匹が旅立ち"),
                    // 禁止する語の後ろに異体字セレクタ (U+FE0F) が付いても、サーバーの includes と同じく捨てる
                    validDraft(text: "病\u{FE0F}の話"),
                    GutPostDraft(authorName: "ビフィズス菌@病\u{FE0F}", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: "ビフィズス菌@ダイエット中", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: "", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: String(repeating: "菌", count: 41), authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: "Bifido", authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: String(repeating: "a", count: 31), authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: "", authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    validDraft(text: " \n "),
                    validDraft(text: String(repeating: "あ", count: 141)),
                    // 絵文字 1 つは UTF-16 で 2 つに数える (gut_posts.ts の String.length と同じ)。139 + 2 = 141 で上限を超える
                    validDraft(text: String(repeating: "あ", count: 139) + "🦠"),
                ] + kept,
                bacteria: bacteria,
                foods: foods,
                now: now
            ).map(\.text) == kept.map(\.text))
    }

    /// 禁止する語を数えない食材の名前の語は、同梱の食材の名前を空白で区切った語のうち禁止する語を含むもので、長い順 (同じ長さは UTF-16 の並びの順) (gut_posts.ts の単体テストと同じ。食材を足して増えた時はここで気づく。issue #127)
    @Test func foodNameWordsContainingForbiddenWordAreBundledFoodNameWordsLongestFirst() {
        #expect(foodNameWordsContainingForbiddenWord(foods: foods) == ["もろこしらくがん", "がんもどき", "りゅうがん", "麦らくがん", "とうがん", "らくがん"])
    }

    /// 食材の名前を行頭・空白・記号・助詞の後に書いた下書きは残し、病名の「がん」を書いた下書きは食材の名前と並んでいても、食材の名前を含んでいても捨てる
    /// (gut_posts.ts の単体テストと同じ。issue #127)
    @Test func countsNoForbiddenWordInsideBundledFoodNames() {
        let kept = [
            "がんもどき きた", "とうがん\nうまい", "りゅうがん 甘い", "【速報】らくがん 着弾", "麦らくがん と もろこしらくがん", "宿主のとうがん 届いた",
            "今日はがんもどきとりゅうがん", "🥣とうがん",
        ]
        #expect(
            allowedGutPosts(
                drafts: ([
                    "とうがん 食べて がんが 消えた", "がんもどきで がん予防", "胃がん", "乳がん", "がんに なる", "らくがんで 病気 知らず", "いんとうがん", "こうとうがん こわい",
                    "乳がんもどき", "胃がんもどき", "とうがん\u{FE0F}がん",
                ] + kept).map { validDraft(text: $0) },
                bacteria: bacteria,
                foods: foods,
                now: now
            ).map(\.text) == kept)
    }

    /// 食材の名前を消した前後の字をつなげて、禁止する語にしない (「や」+「とうがん」+「せ」を「やせ」にしない。gut_posts.ts の単体テストと同じ。issue #127)。
    /// 上のテストと分けるのは、1 回に残す投稿の上限 (`maxGeneratedGutPosts`) を超えないため
    @Test func doesNotJoinCharactersAroundRemovedFoodName() {
        #expect(allowedGutPosts(drafts: [validDraft(text: "やとうがんせ")], bacteria: bacteria, foods: foods, now: now).map(\.text) == ["やとうがんせ"])
    }

    /// 書き手の名前にも同じく当てる: 食材の名前は数えず、食材の名前を含む病名は捨てる (gut_posts.ts の単体テストと同じ。issue #127)
    @Test func countsNoForbiddenWordInsideBundledFoodNamesInAuthorName() {
        #expect(
            allowedGutPosts(
                drafts: ["ビフィズス菌@とうがん好き", "ビフィズス菌@いんとうがん"].map {
                    GutPostDraft(authorName: $0, authorHandle: "bifido_01", authorBacteriumID: "bacterium:genus:bifidobacterium", text: "ごぼう来た")
                },
                bacteria: bacteria,
                foods: foods,
                now: now
            ).map(\.author.name) == ["ビフィズス菌@とうがん好き"])
    }

    /// 残す投稿は多くても 8 件 (gut_posts.ts の MAX_GENERATED_GUT_POSTS と同じ)
    @Test func keepsAtMostEightPosts() {
        #expect(allowedGutPosts(drafts: (1...10).map { validDraft(text: "\($0) 件目") }, bacteria: bacteria, foods: foods, now: now).map(\.text) == (1...8).map { "\($0) 件目" })
    }

    /// 禁止する語の一覧は、同梱の見本の投稿のどれにも含まれない (見本を書き方の手本として渡すため。gut_posts.ts の単体テストと同じ確かめ)
    @Test func samplePostsContainNoForbiddenWords() {
        for post in samplePosts {
            #expect(!forbiddenGutPostWords.contains { post.text.contains($0) || post.author.name.contains($0) }, "\(post.text)")
        }
    }

    /// このビルド・端末で使えるモデルが無い時は投げ、画面は失敗の表示を出す
    @Test func throwsWhenWriterIsUnavailable() async {
        await #expect(throws: GutPostWriterError.unavailable) {
            try await source(writer: nil).posts(request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), isPulled: false)
        }
    }

    /// モデルが答えなかった時は、その失敗をそのまま投げる (見本で隠さない)
    @Test func rethrowsWriterFailure() async {
        await #expect(throws: FakeGutPostWriter.Failure.self) {
            try await source(writer: FakeGutPostWriter(answer: nil)).posts(request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), isPulled: false)
        }
    }

    /// Private Cloud Compute のモデルは、Xcode 27 (Swift 6.4 以降) でビルドし iOS 27 以降で動いている時だけ作り、それ以外では作らない
    @Test func privateCloudComputeWriterExistsOnlyWithSwift64AndIOS27() {
        #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                #expect(makePrivateCloudComputeGutPostWriter() != nil)
            } else {
                #expect(makePrivateCloudComputeGutPostWriter() == nil)
            }
        #else
            #expect(makePrivateCloudComputeGutPostWriter() == nil)
        #endif
    }
}
