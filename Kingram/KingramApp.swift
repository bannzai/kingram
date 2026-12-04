import SwiftData
import SwiftUI

/// きんぐらむのアプリの入口。保存データの入れ物と調整値をここで 1 つずつ作り、全画面に渡す。
@main
struct KingramApp: App {
    /// 記録を保存する入れ物。アプリで 1 つだけ作る
    private let modelContainer: ModelContainer
    /// アプリ全体が見る調整値
    private let tuningStore: TuningStore
    /// 同梱のデータ (Master.json)
    private let master: Master
    /// 腸内SNS の同梱の見本の投稿の全部 (SampleGutPosts.json)。サーバーで AI に投稿を作らせるまで使う
    private let sampleGutPosts: [GutPost]

    /// 保存データの入れ物と調整値を用意する。用意できない時はアプリを止める
    init() {
        do {
            modelContainer = try makeModelContainer(isStoredInMemoryOnly: isStoredInMemoryOnlyRequested())
            tuningStore = try TuningStore()
            master = try loadBundledJSON(type: Master.self, resource: "Master")
            sampleGutPosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
        } catch {
            // 保存データの入れ物と同梱の調整値・データ・見本の投稿は、アプリの作りが正しければ必ず用意できる。用意できない時は作りの誤りなので止める
            fatalError("起動に要るものを用意できない: \(error)")
        }
    }

    /// 6 つのタブの画面を出す window
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(tuningStore)
                .environment(\.master, master)
                // 件数の調整値を init ではなく body で読み、開発者メニューの上書きの後に作り直される source を渡すため
                .environment(
                    \.gutPostSource,
                    SampleGutPostSource(samplePosts: sampleGutPosts, postsPerOpen: tuningStore.tuning.gutPostsPerOpen))
        }
        .modelContainer(modelContainer)
    }
}

/// 端末に保存する記録の型の全部。
let recordModelTypes: [any PersistentModel.Type] = [MealRecord.self, WalkRecord.self, StoolRecord.self, FeelingRecord.self]

/// 記録を保存する入れ物を作る。テストと Preview は `isStoredInMemoryOnly: true` で作り、端末の保存データに触れない。
func makeModelContainer(isStoredInMemoryOnly: Bool) throws -> ModelContainer {
    try ModelContainer(
        for: Schema(recordModelTypes),
        configurations: ModelConfiguration(isStoredInMemoryOnly: isStoredInMemoryOnly)
    )
}

/// UI テストが起動引数 `-inMemoryStore` を渡した時だけ、保存データを端末に書かない入れ物にする。
/// アプリの起動完了前に入れ物を決める必要があるため、開発者メニューではなく起動引数で受け取る。DEBUG ビルドだけで効く。
private func isStoredInMemoryOnlyRequested() -> Bool {
    #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
    #else
        return false
    #endif
}
