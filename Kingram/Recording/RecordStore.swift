import Foundation
import OSLog
import SwiftData

/// 記録を保存する入れ物を作る時に書き出すログ
private let recordStoreLogger = Logger(subsystem: "com.bannzai.kingram", category: "recordStore")

/// 端末に保存する記録の型の全部。
let recordModelTypes: [any PersistentModel.Type] = [MealRecord.self, WalkRecord.self, StoolRecord.self, FeelingRecord.self]

/// 記録の保存データのファイルを、アプリと Widget が共有する保存の場所 (App Group) の中に置く時の場所を返す。
/// App Group の場所が取れない時 (App Group の権限を持たずに作ったビルド) は nil。
// fileManager の既定値 .default: App Group の場所はプロセスに 1 つで、FileManager の作り分けで変わらないため (引数は呼び出し側で差し替えられるように置いた)
func sharedRecordStoreURL(fileManager: FileManager = .default) -> URL? {
    fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?.appending(path: "Kingram.store")
}

/// 記録を保存する入れ物を作る。テストと Preview は `isStoredInMemoryOnly: true` で作り、端末の保存データに触れない。
/// 保存の場所は `recordStoreConfiguration` が決める。
func makeModelContainer(isStoredInMemoryOnly: Bool) throws -> ModelContainer {
    let schema = Schema(recordModelTypes)
    return try ModelContainer(
        for: schema,
        configurations: recordStoreConfiguration(schema: schema, isStoredInMemoryOnly: isStoredInMemoryOnly, sharedStoreURL: sharedRecordStoreURL())
    )
}

/// 記録の保存の設定を返す。`isStoredInMemoryOnly` が真ならメモリの中だけに置く。
/// 端末に保存する時は、Widget からも読めるように App Group の場所 `sharedStoreURL` に置く。
/// `sharedStoreURL` が nil (App Group の場所が取れない) の時は、アプリだけの既定の場所に置き、ログに残す (アプリは動き、Widget だけが記録を読めない)。
func recordStoreConfiguration(schema: Schema, isStoredInMemoryOnly: Bool, sharedStoreURL: URL?) -> ModelConfiguration {
    if isStoredInMemoryOnly {
        return ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    }
    if let sharedStoreURL {
        return ModelConfiguration(schema: schema, url: sharedStoreURL)
    }
    recordStoreLogger.error("App Group の場所が取れないため、記録をアプリだけの場所に保存する (Widget は記録を読めない)")
    return ModelConfiguration(schema: schema, groupContainer: .none)
}

/// Widget が記録を読む入れ物を作れない理由
enum SharedRecordStoreError: Error {
    /// アプリと Widget が共有する保存の場所 (App Group) が取れない (App Group の権限を持たずに作ったビルド)
    case appGroupUnavailable
}

/// Widget が記録を読む入れ物を、App Group の場所 `sharedStoreURL` に作る。
/// 場所が nil の時は、アプリと違って既定の場所に戻さずに投げる (Widget だけの空の保存データを開くと、記録が無いと誤って描くため)。
// sharedStoreURL の既定値 sharedRecordStoreURL(): アプリが記録を置く場所と同じ場所を読むため (テストは nil と一時的な場所を渡す)
func makeSharedModelContainer(sharedStoreURL: URL? = sharedRecordStoreURL()) throws -> ModelContainer {
    guard let sharedStoreURL else {
        throw SharedRecordStoreError.appGroupUnavailable
    }
    let schema = Schema(recordModelTypes)
    return try ModelContainer(for: schema, configurations: recordStoreConfiguration(schema: schema, isStoredInMemoryOnly: false, sharedStoreURL: sharedStoreURL))
}
