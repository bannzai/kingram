import Foundation
import OSLog
import SwiftData

/// 記録を保存する入れ物を作る時に書き出すログ
private let recordStoreLogger = Logger(subsystem: "com.bannzai.kingram", category: "recordStore")

/// 端末に保存する記録の型の全部。
let recordModelTypes: [any PersistentModel.Type] = [MealRecord.self, WalkRecord.self, StoolRecord.self, FeelingRecord.self]

/// 記録の保存データのファイルを、アプリと Widget が共有する保存の場所 (App Group) の中に置く時の場所を返す。
/// App Group の場所が取れない時 (App Group の権限を持たずに作ったビルド) は nil。
func sharedRecordStoreURL(fileManager: FileManager = .default) -> URL? {
    fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?.appending(path: "Kingram.store")
}

/// 記録を保存する入れ物を作る。テストと Preview は `isStoredInMemoryOnly: true` で作り、端末の保存データに触れない。
/// 端末に保存する時は、Widget からも読めるように App Group の場所 (`sharedRecordStoreURL()`) に置く。
/// App Group の場所が取れない時は、アプリだけの既定の場所に置き、ログに残す (アプリは動き、Widget だけが記録を読めない)。
func makeModelContainer(isStoredInMemoryOnly: Bool) throws -> ModelContainer {
    let schema = Schema(recordModelTypes)
    let configuration: ModelConfiguration
    if isStoredInMemoryOnly {
        configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    } else if let url = sharedRecordStoreURL() {
        configuration = ModelConfiguration(schema: schema, url: url)
    } else {
        recordStoreLogger.error("App Group の場所が取れないため、記録をアプリだけの場所に保存する (Widget は記録を読めない)")
        configuration = ModelConfiguration(schema: schema, groupContainer: .none)
    }
    return try ModelContainer(for: schema, configurations: configuration)
}
