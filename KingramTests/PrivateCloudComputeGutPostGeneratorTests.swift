import Foundation
import Testing

@testable import Kingram

/// 答えを決めておき、渡された指示の文と記録の文を覚える `GutPostWriter`。本物のモデル (Private Cloud Compute) の代わりに使う
nonisolated final class FakeGutPostWriter: GutPostWriter, @unchecked Sendable {
    /// 返す下書き。nil の時は失敗する
    var answer: [GutPostDraft]?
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

/// 投稿を作るモデルを選ぶ処理と、Private Cloud Compute に投稿を書かせる `PrivateCloudComputeGutPostGenerator` のテスト (issue #98・#147)。
struct PrivateCloudComputeGutPostGeneratorTests {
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

    /// `writer` に書かせる generator
    func generator(writer: any GutPostWriter) -> PrivateCloudComputeGutPostGenerator {
        PrivateCloudComputeGutPostGenerator(writer: writer, bacteria: bacteria, foods: foods, samplePosts: samplePosts, now: { [now] in now })
    }

    /// App Store で配るビルド (開発者メニューが無い) は、保存してある値を見ずに Private Cloud Compute で作る (Claude を呼ばない。issue #147)
    @Test func buildWithoutDeveloperMenuAlwaysUsesPrivateCloudCompute() {
        for savedRawValue in [nil, "server", "privateCloudCompute", "unknown"] {
            #expect(selectedGutPostModel(savedRawValue: savedRawValue, hasDeveloperMenu: false) == .privateCloudCompute)
        }
    }

    /// 開発者メニューのあるビルドは、保存した値のモデルを使い、選んでいない時と知らない値の時は Private Cloud Compute で作る (issue #147)
    @Test func buildWithDeveloperMenuUsesSavedModel() {
        #expect(selectedGutPostModel(savedRawValue: "privateCloudCompute", hasDeveloperMenu: true) == .privateCloudCompute)
        #expect(selectedGutPostModel(savedRawValue: "server", hasDeveloperMenu: true) == .server)
        #expect(selectedGutPostModel(savedRawValue: nil, hasDeveloperMenu: true) == .privateCloudCompute)
        #expect(selectedGutPostModel(savedRawValue: "unknown", hasDeveloperMenu: true) == .privateCloudCompute)
    }

    /// モデルには、菌の一覧と見本を含む指示の文と、サーバーへ送るのと同じ JSON の記録を渡す。うんちの無い日は stool を null で書く
    @Test func writerReceivesInstructionsAndRequestJSON() async throws {
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft()])
        _ = await generator(writer: writer).generatedPosts(
            request: GutPostRequest(meals: [GutPostRequest.Meal(foodName: "納豆", grams: 50), GutPostRequest.Meal(foodName: "ごぼう", grams: nil)], walkMinutes: 30, stool: nil),
            previousGenerationCount: 0)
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
        // 旅立った菌の数をうんちの回数と取り違えさせない (issue #147)
        #expect(arguments.instructions.contains("記録の stool.departedCount は、その日のうんちで腸から外へ旅立った菌の数の合計です。うんちの回数ではありません。"))
        // 1 件の投稿の話題を 1 つか 2 つまでにする (owner の指定。issue #154)
        #expect(arguments.instructions.contains("1 件の投稿に書く話題は 1 つか 2 つまでにしてください。"))
        // 菌でない投稿者 (腸内ニュース速報など) の見本は渡さない (gut_posts.ts と同じ)
        for post in samplePosts where post.author.bacteriumID == nil {
            #expect(!arguments.instructions.contains(post.author.handle))
        }
    }

    /// うんちのある日は、旅立った菌の数を送る
    @Test func promptIncludesDepartedCount() throws {
        #expect(
            try promptRecord(prompt: gutPostPrompt(request: GutPostRequest(meals: [], walkMinutes: 0, stool: GutPostRequest.Stool(departedCount: 12)), previousGenerationCount: 0))
                == ["meals": [], "walkMinutes": 0, "stool": ["departedCount": 12]] as NSDictionary)
    }

    /// その日の最初の回は記録だけを渡し、2 回目からは、前と違う話題を回数の順に 1 つ選んで書かせる文を足す。話題を全部使った次の回は最初の話題に戻る
    /// (サーバーの Claude の道 `gut_posts.ts` と同じ。issue #105・#147)
    @Test func promptAddsTopicFromSecondGeneration() throws {
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        #expect(try decodedGutPostPrompt(prompt: gutPostPrompt(request: request, previousGenerationCount: 0)) == DecodedGutPostPrompt(request: request, topicSentence: nil))
        for (previousGenerationCount, topic) in [(1, additionalGutPostTopics[0]), (9, "明日の食事の予想"), (10, additionalGutPostTopics[0])] {
            #expect(
                try decodedGutPostPrompt(prompt: gutPostPrompt(request: request, previousGenerationCount: previousGenerationCount))
                    == DecodedGutPostPrompt(
                        request: request, topicSentence: "今日の投稿は前にも書いてもらいました。前と同じ話の繰り返しにならないよう、今回は今日の記録を話題にしながら「\(topic)」を中心に書いてください。"))
        }
        #expect(additionalGutPostTopics.count == 9)
    }

    /// 2 回目からは、話題を足した記録の文をモデルに渡す
    @Test func writerReceivesTopicFromSecondGeneration() async throws {
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft()])
        let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)
        _ = await generator(writer: writer).generatedPosts(request: request, previousGenerationCount: 2)
        #expect(
            try writer.receivedArguments.map { try decodedGutPostPrompt(prompt: $0.prompt) }
                == [decodedGutPostPrompt(prompt: gutPostPrompt(request: request, previousGenerationCount: 2))])
        #expect(writer.receivedArguments.first?.prompt.contains("「\(additionalGutPostTopics[1])」") == true)
    }

    /// 記録の文 `prompt` が「宿主の今日の記録:」の行で始まることを確かめ、続く JSON を辞書にして返す (JSON の項目の順は JSONEncoder が決めるため、辞書で比べる)
    func promptRecord(prompt: String) throws -> NSDictionary {
        let header = "宿主の今日の記録:\n"
        #expect(prompt.hasPrefix(header))
        return try #require(JSONSerialization.jsonObject(with: Data(prompt.dropFirst(header.count).utf8)) as? NSDictionary)
    }

    /// 残した投稿は、書き手の菌と本文をそのまま持ち、答えの順に今から 1 分ずつ前の時刻になる
    @Test func keptPostsKeepAuthorAndOrder() async throws {
        let posts = try #require(
            await generator(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "1 件目"), bifidobacteriumGutPostDraft(text: "2 件目")])).generatedPosts(
                request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), previousGenerationCount: 0))
        #expect(posts.map(\.text) == ["1 件目", "2 件目"])
        #expect(posts.map(\.postedDateTime) == [now, now.addingTimeInterval(-60)])
        #expect(posts.first?.author.name == "ビフィズス菌@意識高い系")
        #expect(posts.first?.author.handle == "bifido_01")
        #expect(posts.first?.author.bacteriumID == "bacterium:genus:bifidobacterium")
        #expect(Set(posts.map(\.id)).count == 2)
    }

    /// 書き手の菌が一覧に無い・禁止する語を含む・名前や本文が空か長すぎる・@ の後ろの形が違う下書きは捨て、ちょうど上限の長さは残す
    @Test func dropsDraftsThatBreakRules() {
        let valid = bifidobacteriumGutPostDraft()
        // 上限ちょうど (本文 140 文字・名前 40 文字・handle 30 文字) と handle の下限 1 文字は残す
        let kept = [
            valid,
            bifidobacteriumGutPostDraft(text: String(repeating: "あ", count: 140)),
            GutPostDraft(authorName: String(repeating: "菌", count: 40), authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: "名前 40 文字"),
            GutPostDraft(authorName: valid.authorName, authorHandle: String(repeating: "a", count: 30), authorBacteriumID: valid.authorBacteriumID, text: "handle 30 文字"),
            GutPostDraft(authorName: valid.authorName, authorHandle: "a", authorBacteriumID: valid.authorBacteriumID, text: "handle 1 文字"),
            // 「匹」に形の似た字は残す (issue #121)
            bifidobacteriumGutPostDraft(text: "引き続き 発酵"),
        ]
        #expect(
            allowedGutPosts(
                drafts: [
                    GutPostDraft(authorName: valid.authorName, authorHandle: valid.authorHandle, authorBacteriumID: "bacterium:genus:unknown", text: valid.text),
                    bifidobacteriumGutPostDraft(text: "便秘ぎみ"),
                    // 菌の個数は書かせない (issue #121)
                    bifidobacteriumGutPostDraft(text: "うんちで 12 匹が旅立ち"),
                    // 禁止する語の後ろに異体字セレクタ (U+FE0F) が付いても、サーバーの includes と同じく捨てる
                    bifidobacteriumGutPostDraft(text: "病\u{FE0F}の話"),
                    GutPostDraft(authorName: "ビフィズス菌@病\u{FE0F}", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: "ビフィズス菌@ダイエット中", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: "", authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: String(repeating: "菌", count: 41), authorHandle: valid.authorHandle, authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: "Bifido", authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: String(repeating: "a", count: 31), authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    GutPostDraft(authorName: valid.authorName, authorHandle: "", authorBacteriumID: valid.authorBacteriumID, text: valid.text),
                    bifidobacteriumGutPostDraft(text: " \n "),
                    bifidobacteriumGutPostDraft(text: String(repeating: "あ", count: 141)),
                    // 絵文字 1 つは UTF-16 で 2 つに数える (gut_posts.ts の String.length と同じ)。139 + 2 = 141 で上限を超える
                    bifidobacteriumGutPostDraft(text: String(repeating: "あ", count: 139) + "🦠"),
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
                ] + kept).map { bifidobacteriumGutPostDraft(text: $0) },
                bacteria: bacteria,
                foods: foods,
                now: now
            ).map(\.text) == kept)
    }

    /// 食材の名前を消した前後の字をつなげて、禁止する語にしない (「や」+「とうがん」+「せ」を「やせ」にしない。gut_posts.ts の単体テストと同じ。issue #127)。
    /// 上のテストと分けるのは、1 回に残す投稿の上限 (`maxGeneratedGutPosts`) を超えないため
    @Test func doesNotJoinCharactersAroundRemovedFoodName() {
        #expect(allowedGutPosts(drafts: [bifidobacteriumGutPostDraft(text: "やとうがんせ")], bacteria: bacteria, foods: foods, now: now).map(\.text) == ["やとうがんせ"])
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
        #expect(allowedGutPosts(drafts: (1...10).map { bifidobacteriumGutPostDraft(text: "\($0) 件目") }, bacteria: bacteria, foods: foods, now: now).map(\.text) == (1...8).map { "\($0) 件目" })
    }

    /// 禁止する語の一覧は、同梱の見本の投稿のどれにも含まれない (見本を書き方の手本として渡すため。gut_posts.ts の単体テストと同じ確かめ)
    @Test func samplePostsContainNoForbiddenWords() {
        for post in samplePosts {
            #expect(!forbiddenGutPostWords.contains { post.text.contains($0) || post.author.name.contains($0) }, "\(post.text)")
        }
    }

    /// このビルド・端末で Private Cloud Compute を使えない時は、投稿を作るものを作らない (`DailyGutPostSource` が代わりの投稿を出す)
    @Test func noGeneratorWhenWriterIsUnavailable() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        #expect(makeGutPostGenerator(model: .privateCloudCompute, writer: nil, server: nil, master: master, samplePosts: samplePosts) == nil)
        #expect(makeGutPostGenerator(model: .privateCloudCompute, writer: FakeGutPostWriter(answer: nil), server: nil, master: master, samplePosts: samplePosts) is PrivateCloudComputeGutPostGenerator)
    }

    /// モデルが答えなかった時と、残してよい投稿が 1 件も無い時は nil (作れなかった) を返す
    @Test func returnsNilWhenWriterFailsOrNoDraftIsAllowed() async {
        for answer in [nil, [], [bifidobacteriumGutPostDraft(text: "便秘ぎみ")]] as [[GutPostDraft]?] {
            #expect(await generator(writer: FakeGutPostWriter(answer: answer)).generatedPosts(request: GutPostRequest(meals: [], walkMinutes: 0, stool: nil), previousGenerationCount: 0) == nil)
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

/// モデルに渡す記録の文 (`gutPostPrompt` の返り値) を読み戻したもの。
/// JSONEncoder はキーの並びを決めないため、文字列のままではなく記録と話題の文に分けて比べる
nonisolated struct DecodedGutPostPrompt: Equatable {
    /// 記録の JSON を読み戻した依頼
    let request: GutPostRequest
    /// 2 回目からの生成で足す話題の文。最初の回は nil
    let topicSentence: String?
}

/// 記録の文 `prompt` を、見出しの行・記録の JSON の行・話題の行 (あれば) に分けて読み戻す。形が違う時は投げる
func decodedGutPostPrompt(prompt: String) throws -> DecodedGutPostPrompt {
    let lines = prompt.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines.first == "宿主の今日の記録:")
    #expect(lines.count == 2 || lines.count == 3)
    return DecodedGutPostPrompt(
        request: try JSONDecoder().decode(GutPostRequest.self, from: Data(try #require(lines.dropFirst().first).utf8)), topicSentence: lines.dropFirst(2).first)
}

/// Private Cloud Compute で作る道の `DailyGutPostSource` のテスト。App Store で配るビルドで Claude (`generateGutPosts`) を呼ばないこと、作れない時に代わりの投稿を出すこと、
/// 腸を公開している時だけ新しく作った投稿を公開の投稿として送ること (issue #147)。
@MainActor
struct DailyGutPostSourceTests {
    /// 同梱のデータ
    let master: Master
    /// 同梱の見本の投稿
    let samplePosts: [GutPost]
    /// 2026-12-05 12:00 (UTC)。端末の時間帯が UTC から 12 時間以内なら、どれも同じ日の中ほどになる
    let now = Date(timeIntervalSince1970: 1_796_428_800 + 12 * 60 * 60)
    /// 記録を変えずに開き直す・引っ張る時の依頼
    let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)

    /// 同梱の Master.json と SampleGutPosts.json を読む。読めない時は投げ、全てのテストが失敗する
    init() throws {
        master = try loadBundledJSON(type: Master.self, resource: "Master")
        samplePosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
    }

    /// 毎回別のファイルに置く投稿の置き場所 (テストどうしで持ち越さないため)
    func temporaryCache() -> GutPostCache {
        GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "DailyGutPostSourceTests-\(UUID().uuidString).json"))
    }

    /// `generator` で作り、`server` に公開の投稿を送る `DailyGutPostSource`。送ることは許可している
    func source(generator: (any GutPostGenerator)?, server: CountingKingramServer?, cache: GutPostCache) -> DailyGutPostSource {
        DailyGutPostSource(
            generator: generator, server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: cache, isSendingAllowed: { _ in true },
            now: { [now] in now })
    }

    /// `writer` に書かせる Private Cloud Compute の generator
    func privateCloudComputeGenerator(writer: FakeGutPostWriter) -> PrivateCloudComputeGutPostGenerator {
        PrivateCloudComputeGutPostGenerator(writer: writer, bacteria: master.bacteria, foods: master.foods, samplePosts: samplePosts, now: { [now] in now })
    }

    /// App Store で配るビルド (開発者メニューが無い) は、Claude の道を保存していても、開く・引っ張る・開き直す・記録を変えて開くのどの道でも `generateGutPosts` を呼ばない。
    /// Private Cloud Compute を使える時はそれで作り、使えない時は同梱の見本を出す
    @Test func appStoreBuildNeverCallsGenerateGutPosts() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([GutPost(id: UUID(), author: GutPostAuthor(name: "Claude の道", handle: "claude", bacteriumID: nil), text: "Claude", postedDateTime: now)]))
        let model = selectedGutPostModel(savedRawValue: GutPostModel.server.rawValue, hasDeveloperMenu: false)
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "Private Cloud Compute 1")])
        let cache = temporaryCache()
        let makeSource = {
            source(generator: makeGutPostGenerator(model: model, writer: writer, server: server, master: master, samplePosts: samplePosts), server: server, cache: cache)
        }
        #expect(try await makeSource().posts(request: request, isPulled: false).map(\.text) == ["Private Cloud Compute 1"])
        writer.answer = [bifidobacteriumGutPostDraft(text: "Private Cloud Compute 2")]
        #expect(try await makeSource().posts(request: request, isPulled: true).map(\.text) == ["Private Cloud Compute 2", "Private Cloud Compute 1"])
        #expect(try await makeSource().posts(request: request, isPulled: false).map(\.text) == ["Private Cloud Compute 2", "Private Cloud Compute 1"])
        // 記録を変えて開くと、もう一度 Private Cloud Compute で作る
        writer.answer = [bifidobacteriumGutPostDraft(text: "Private Cloud Compute 3")]
        #expect(
            try await makeSource().posts(request: GutPostRequest(meals: [], walkMinutes: 30, stool: nil), isPulled: false).map(\.text)
                == ["Private Cloud Compute 3", "Private Cloud Compute 2", "Private Cloud Compute 1"])
        #expect(writer.receivedArguments.count == 3)
        let unavailableSource = source(
            generator: makeGutPostGenerator(model: model, writer: nil, server: server, master: master, samplePosts: samplePosts), server: server, cache: temporaryCache())
        for isPulled in [false, true] {
            #expect(Set(try await unavailableSource.posts(request: request, isPulled: isPulled).map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
        }
        #expect(server.receivedRequests.isEmpty)
    }

    /// Private Cloud Compute を使えない時 (generator が nil) は、送る許可を聞かず、その日に受け取った投稿をそのまま、無ければ同梱の見本を出す
    @Test func unavailableModelShowsTodaysPostsOrSamples() async throws {
        let cache = temporaryCache()
        let unavailableSource = source(generator: nil, server: nil, cache: cache)
        #expect(unavailableSource.sendingConsentFeature == nil)
        #expect(source(generator: privateCloudComputeGenerator(writer: FakeGutPostWriter(answer: nil)), server: nil, cache: cache).sendingConsentFeature == .gutPost)
        #expect(Set(try await unavailableSource.posts(request: request, isPulled: false).map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
        _ = try await source(generator: privateCloudComputeGenerator(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "その日の投稿")])), server: nil, cache: cache)
            .posts(request: request, isPulled: false)
        for isPulled in [false, true] {
            #expect(try await unavailableSource.posts(request: request, isPulled: isPulled).map(\.text) == ["その日の投稿"])
        }
    }

    /// モデルが答えなかった時と、残してよい投稿が無かった時は、その日に受け取った投稿をそのまま、無ければ同梱の見本を出す
    @Test func failedGenerationShowsTodaysPostsOrSamples() async throws {
        for answer in [nil, [bifidobacteriumGutPostDraft(text: "便秘ぎみ")]] as [[GutPostDraft]?] {
            let writer = FakeGutPostWriter(answer: answer)
            let gutPostSource = source(generator: privateCloudComputeGenerator(writer: writer), server: nil, cache: temporaryCache())
            #expect(Set(try await gutPostSource.posts(request: request, isPulled: false).map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
            writer.answer = [bifidobacteriumGutPostDraft(text: "その日の投稿")]
            _ = try await gutPostSource.posts(request: request, isPulled: true)
            writer.answer = answer
            #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["その日の投稿"])
            #expect(writer.receivedArguments.count == 3)
        }
    }

    /// 腸を公開している時は、新しく足した投稿だけを公開の投稿として送る。開き直した時 (作らない時) と、前に足した投稿と同じ本文の投稿は送らない
    @Test func newPostsAreSubmittedOnlyWhilePublished() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "kingram01")
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "1 件目"), bifidobacteriumGutPostDraft(text: "2 件目")])
        let gutPostSource = source(generator: privateCloudComputeGenerator(writer: writer), server: server, cache: temporaryCache())
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "1 件目"), bifidobacteriumGutPostDraft(text: "2 件目")]])
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        writer.answer = [bifidobacteriumGutPostDraft(text: "3 件目"), bifidobacteriumGutPostDraft(text: "1 件目")]
        _ = try await gutPostSource.posts(request: request, isPulled: true)
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "1 件目"), bifidobacteriumGutPostDraft(text: "2 件目")], [bifidobacteriumGutPostDraft(text: "3 件目")]])
        // 新しい投稿が 1 件も無い回は送らない
        _ = try await gutPostSource.posts(request: request, isPulled: true)
        #expect(server.submittedPosts.count == 2)
        #expect(server.receivedRequests.isEmpty)
    }

    /// 公開の投稿を送れなかった時も、作った投稿は自分の画面に出す。送れなかった投稿は送り直さず、次に足した投稿だけを送る
    @Test func failedSubmissionStillShowsPostsAndIsNotRetried() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "kingram01")
        server.failsSubmittingGutPosts = true
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "1 件目")])
        let gutPostSource = source(generator: privateCloudComputeGenerator(writer: writer), server: server, cache: temporaryCache())
        #expect(try await gutPostSource.posts(request: request, isPulled: false).map(\.text) == ["1 件目"])
        #expect(try await gutPostSource.posts(request: request, isPulled: false).map(\.text) == ["1 件目"])
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "1 件目")]])
        server.failsSubmittingGutPosts = false
        writer.answer = [bifidobacteriumGutPostDraft(text: "2 件目")]
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["2 件目", "1 件目"])
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "1 件目")], [bifidobacteriumGutPostDraft(text: "2 件目")]])
    }

    /// 受け取りを始めた後に置き場所を空にした時 (公開しているかを確かめる間に腸を公開した時) は、その受け取りで作った投稿を公開の投稿として送らず、自分の画面には出す
    @Test func postsMadeBeforePublishingAreNotSubmitted() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "kingram01")
        let cache = temporaryCache()
        server.onFetchingMyPublicGut = { cache.clear() }
        #expect(
            try await source(
                generator: privateCloudComputeGenerator(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "公開する前")])), server: server, cache: cache
            ).posts(request: request, isPulled: false).map(\.text) == ["公開する前"])
        #expect(server.submittedPosts.isEmpty)
    }

    /// 公開の投稿を送るのを待つ間に日が変わった時は、前の日の記録への投稿を出さず、新しい日の投稿 (無ければ見本) を出す
    @Test func dayChangedWhileSubmittingDoesNotShowPreviousDayPosts() async throws {
        var currentDateTime = now
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "kingram01")
        // 24 時間: テストを動かす端末の時間帯にかかわらず、日付を 1 日進めるため
        server.onSubmittingGutPosts = { currentDateTime = currentDateTime.addingTimeInterval(24 * 60 * 60) }
        #expect(
            try await DailyGutPostSource(
                generator: privateCloudComputeGenerator(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "前の日")])), server: server,
                sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3), cache: temporaryCache(), isSendingAllowed: { _ in true },
                now: { currentDateTime }
            ).posts(request: request, isPulled: false).map(\.text).contains("前の日") == false)
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "前の日")]])
    }

    /// 腸を公開していない時と、公開しているかを確かめられない時は送らない
    @Test(arguments: [MyPublicGut(followCode: nil), nil]) func postsAreNotSubmittedWithoutPublishedGut(myPublicGut: MyPublicGut?) async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = myPublicGut
        #expect(
            try await source(generator: privateCloudComputeGenerator(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "1 件目")])), server: server, cache: temporaryCache())
                .posts(request: request, isPulled: false).map(\.text) == ["1 件目"])
        #expect(server.submittedPosts.isEmpty)
    }

    /// 開発者メニューで選ぶ Claude の道は、サーバーが公開の投稿への保存まで済ませるため、腸を公開していても送らない (二重に保存させない)
    @Test func serverGeneratedPostsAreNotSubmitted() async throws {
        let server = CountingKingramServer(gutPostAnswer: .posts([GutPost(id: UUID(), author: GutPostAuthor(name: "ビフィズス菌", handle: "bifido", bacteriumID: "bacterium:genus:bifidobacterium"), text: "Claude", postedDateTime: now)]))
        server.myPublicGut = MyPublicGut(followCode: "kingram01")
        #expect(try await source(generator: ServerGutPostGenerator(server: server), server: server, cache: temporaryCache()).posts(request: request, isPulled: false).map(\.text) == ["Claude"])
        #expect(server.submittedPosts.isEmpty)
    }
}
