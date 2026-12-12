import Foundation

// 同じ見本の記録から、Private Cloud Compute (PCC) の道で菌の投稿を作り、結果を JSON に書く比べるための実行 (issue #98)。
// アプリの投稿を作る処理 (Kingram/GutPost/LanguageModelGutPostSource.swift の指示の文・記録の文・残す判定) をそのまま一緒にコンパイルして使う。
// Claude の道 (run.sh が claude -p で呼ぶ) の答えにも、`filter` で同じ残す判定を当てる。
// 使い方は tools/gut-post-comparison/README.md

/// 見本の記録 1 件 (requests.json の 1 件)
struct ComparisonRequest: Decodable {
    /// 記録の名前
    var id: String
    /// どんな日か
    var note: String
    /// サーバーへ送るのと同じ記録
    var request: GutPostRequest
}

/// 1 回の実行の結果
struct ComparisonRun: Encodable {
    /// 見本の記録の名前
    var requestID: String
    /// 何回目か (1 から)
    var attempt: Int
    /// かかった秒
    var seconds: Double
    /// モデルが返した下書き (失敗した時は空)
    var drafts: [ComparisonDraft]
    /// 残す判定を通った投稿の本文の数
    var keptCount: Int
    /// 残す判定で捨てた下書きの本文
    var droppedTexts: [String]
    /// 失敗の文 (成功した時は nil)
    var error: String?
}

/// 下書き 1 件を JSON に書く形 (GutPostDraft は Encodable にしていないため、実行の記録のためだけに置く)
struct ComparisonDraft: Codable {
    /// 投稿した菌の名前
    var authorName: String
    /// @ の後ろ
    var authorHandle: String
    /// 同梱の菌の ID
    var authorBacteriumID: String
    /// 本文
    var text: String
}

/// `path` の JSON を `type` に起こす
func decodeJSONFile<T: Decodable>(type: T.Type, path: String) throws -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

/// `value` を読みやすい JSON にして `path` に書く
func writeJSONFile(value: some Encodable, path: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(value).write(to: URL(fileURLWithPath: path))
}

/// 下書きを残す判定に当て、残した数と捨てた本文を返す
func judge(drafts: [GutPostDraft], bacteria: [Bacterium]) -> (keptCount: Int, droppedTexts: [String]) {
    let kept = allowedGutPosts(drafts: drafts, bacteria: bacteria, now: Date())
    // 上限 (8 件) を超えて捨てた分も捨てた側に数えるため、残した本文を前から 1 件ずつ消していく
    var remaining = kept.map(\.text)
    return (
        kept.count,
        drafts.map(\.text).filter { text in
            guard let index = remaining.firstIndex(of: text) else { return true }
            remaining.remove(at: index)
            return false
        }
    )
}

/// Claude の道の 1 回の答え (run-claude.sh が書く claude-answers.json の 1 件)
struct ClaudeAnswer: Decodable {
    /// 見本の記録の名前
    var requestID: String
    /// 何回目か (1 から)
    var attempt: Int
    /// かかった秒
    var seconds: Double
    /// 答えの下書き (失敗した時は nil)
    var drafts: [ComparisonDraft]?
    /// 失敗の文 (成功した時は nil)
    var error: String?
}

/// コマンドの引数 (使い方は README.md)
let arguments = CommandLine.arguments
guard arguments.count >= 6 else {
    FileHandle.standardError.write(Data("usage: gut-post-comparison (pcc <runs> | filter <claude-answers.json>) <Master.json> <SampleGutPosts.json> <requests.json> <out-dir>\n".utf8))
    exit(2)
}
/// pcc (PCC で作る) か filter (Claude の道の答えに残す判定を当てる)
let mode = arguments[1]
/// 書き手にしてよい菌の一覧
let bacteria = try decodeJSONFile(type: Master.self, path: arguments[3]).bacteria
/// 書き方の見本
let samplePosts = try decodeJSONFile(type: [GutPost].self, path: arguments[4])
/// 見本の記録
let requests = try decodeJSONFile(type: [ComparisonRequest].self, path: arguments[5])
/// 結果を書くディレクトリ
let outDirectory = arguments[6]
try FileManager.default.createDirectory(atPath: outDirectory, withIntermediateDirectories: true)

switch mode {
case "pcc":
    // 2 つの道へ同じ文を渡すため、指示の文と記録の文をファイルにも書く (run.sh が Claude の道に渡す)
    try gutPostInstructions(bacteria: bacteria, samplePosts: samplePosts).write(toFile: "\(outDirectory)/instructions.txt", atomically: true, encoding: .utf8)
    for comparisonRequest in requests {
        try gutPostPrompt(request: comparisonRequest.request).write(toFile: "\(outDirectory)/prompt-\(comparisonRequest.id).txt", atomically: true, encoding: .utf8)
    }
    guard let writer = makePrivateCloudComputeGutPostWriter() else {
        FileHandle.standardError.write(Data("このビルドでは Private Cloud Compute を使えない (Xcode 27 の SDK と macOS 27 が要る)\n".utf8))
        exit(1)
    }
    var runs: [ComparisonRun] = []
    for comparisonRequest in requests {
        for attempt in 1...(Int(arguments[2]) ?? 1) {
            let start = Date()
            do {
                let drafts = try await writer.drafts(
                    instructions: try gutPostInstructions(bacteria: bacteria, samplePosts: samplePosts), prompt: try gutPostPrompt(request: comparisonRequest.request))
                let result = judge(drafts: drafts, bacteria: bacteria)
                runs.append(
                    ComparisonRun(
                        requestID: comparisonRequest.id, attempt: attempt, seconds: Date().timeIntervalSince(start),
                        drafts: drafts.map { ComparisonDraft(authorName: $0.authorName, authorHandle: $0.authorHandle, authorBacteriumID: $0.authorBacteriumID, text: $0.text) },
                        keptCount: result.keptCount, droppedTexts: result.droppedTexts, error: nil))
            } catch {
                runs.append(
                    ComparisonRun(
                        requestID: comparisonRequest.id, attempt: attempt, seconds: Date().timeIntervalSince(start), drafts: [], keptCount: 0, droppedTexts: [],
                        error: String(reflecting: error)))
            }
            print("pcc \(comparisonRequest.id) #\(attempt): \(runs.last?.error ?? "ok \(runs.last?.keptCount ?? 0) kept")")
        }
    }
    try writeJSONFile(value: runs, path: "\(outDirectory)/pcc-runs.json")
case "filter":
    // Claude の道の答え (run.sh が書いた、実行ごとの下書きか失敗の文) に、同じ残す判定を当てる
    let runs = try decodeJSONFile(type: [ClaudeAnswer].self, path: arguments[2]).map { answer in
        let result = judge(
            drafts: (answer.drafts ?? []).map { GutPostDraft(authorName: $0.authorName, authorHandle: $0.authorHandle, authorBacteriumID: $0.authorBacteriumID, text: $0.text) },
            bacteria: bacteria)
        return ComparisonRun(
            requestID: answer.requestID, attempt: answer.attempt, seconds: answer.seconds, drafts: answer.drafts ?? [], keptCount: result.keptCount,
            droppedTexts: result.droppedTexts, error: answer.error)
    }
    try writeJSONFile(value: runs, path: "\(outDirectory)/claude-runs.json")
default:
    FileHandle.standardError.write(Data("unknown mode: \(mode)\n".utf8))
    exit(2)
}
