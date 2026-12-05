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
    /// UI テストが起動引数で頼んだ時だけ使う、画面の段階ごとの表示を確かめるための `GutPostSource`。頼んでいない時は nil
    private let uiTestGutPostSource: (any GutPostSource)?
    /// Firebase の準備ができたか。`GoogleService-Info.plist` が入っていないビルドでは false で、サーバーの機能を使わない
    private let isFirebaseConfigured: Bool

    /// 保存データの入れ物・調整値・同梱のデータ・腸内SNS の見本の投稿を用意する。用意できない時はアプリを止める
    init() {
        isFirebaseConfigured = configureFirebaseIfAvailable()
        do {
            modelContainer = try makeModelContainer(isStoredInMemoryOnly: isStoredInMemoryOnlyRequested())
            tuningStore = try makeTuningStoreAtLaunch()
            master = try loadBundledJSON(type: Master.self, resource: "Master")
            sampleGutPosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
            uiTestGutPostSource = makeUITestGutPostSourceIfRequested()
        } catch {
            // 保存データの入れ物と同梱の調整値・データ・見本の投稿は、アプリの作りが正しければ必ず用意できる (壊れた上書きは makeTuningStoreAtLaunch が消して読み直す)。用意できない時は作りの誤りなので止める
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
                    uiTestGutPostSource
                        ?? SampleGutPostSource(
                            samplePosts: sampleGutPosts, postsPerOpen: tuningStore.tuning.gutPostsPerOpen))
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

/// UI テストが起動引数で頼んだ時だけ、画面の段階ごとの表示を確かめるための `GutPostSource` を作る。頼んでいない時は nil。
/// `-uiTestGutPostSource` は何回目の受け取りかを返し、`-uiTestGutPostSourceFailing` は失敗し、`-uiTestGutPostSourceEmpty` は 0 件を返し、
/// `-uiTestGutPostSourceNeverReturning` は返さない。腸内SNS の画面が最初に開かれる前に投稿を受け取るものを決める必要があり、
/// 開発者メニューで差し替えると画面を開いた時の 1 回目の受け取りを差し替えられないため、起動引数で受け取る。DEBUG ビルドだけで効く。
private func makeUITestGutPostSourceIfRequested() -> (any GutPostSource)? {
    #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTestGutPostSource") { return UITestGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceFailing") { return UITestFailingGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceEmpty") { return UITestEmptyGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceNeverReturning") { return UITestNeverReturningGutPostSource() }
        return nil
    #else
        return nil
    #endif
}
