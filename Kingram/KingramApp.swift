import SwiftData
import SwiftUI

/// きんぐらむのアプリの入口。保存データの入れ物と調整値をここで 1 つずつ作り、全画面に渡す。
@main
struct KingramApp: App {
    /// 記録を保存する入れ物。アプリで 1 つだけ作る
    private let modelContainer: ModelContainer
    /// アプリ全体が見る調整値
    private let tuningStore: TuningStore

    /// 保存データの入れ物と調整値を用意する。用意できない時はアプリを止める
    init() {
        do {
            modelContainer = try makeModelContainer(isStoredInMemoryOnly: isStoredInMemoryOnlyRequested())
            tuningStore = try makeTuningStoreAtLaunch()
            #if DEBUG
                // UI テストが起動引数 `-sampleRecords` を渡した時だけ、見本の記録を入れる。
                // 見本の記録を入れる開発者メニュー (https://github.com/bannzai/kingram/issues/8) がまだ無く、記録の画面も仮の画面のため、
                // UI テストが記録を入れる経路がほかに無い。開発者メニューができたら、UI テストはそちらから入れる形に替えられる
                if ProcessInfo.processInfo.arguments.contains("-sampleRecords") {
                    try insertSampleRecords(context: modelContainer.mainContext, now: .now, calendar: .current)
                }
            #endif
        } catch {
            // 保存データの入れ物と同梱の調整値は、アプリの作りが正しければ必ず用意できる (壊れた上書きは makeTuningStoreAtLaunch が消して読み直す)。用意できない時は作りの誤りなので止める
            fatalError("起動に要るものを用意できない: \(error)")
        }
    }

    /// 6 つのタブの画面を出す window
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(tuningStore)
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
