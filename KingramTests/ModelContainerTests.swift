import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 記録を保存する入れ物のテスト。
struct ModelContainerTests {
    /// 端末に保存しない入れ物に、6 つの記録の型を 1 件ずつ入れて保存し、型ごとに 1 件ずつ読み出せる (入れ物の型の一覧に載せ忘れた型があると、入れる時か読む時に失敗する)。
    @MainActor
    @Test func storesAndFetchesEveryRecordType() throws {
        // 入れ物を変数で持ち続ける。mainContext だけを持つと、入れ物が先に解放されて読み書きの途中で止まる (仮説。CI で 1 回このテストが落ちた)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        container.mainContext.insert(MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06084", grams: 100))
        container.mainContext.insert(WalkRecord(walkedDateTime: date, minutes: 30))
        container.mainContext.insert(StoolRecord(passedDateTime: date, form: .banana))
        container.mainContext.insert(FeelingRecord(feltDate: feltDate(dateTime: date, timeZone: .gmt), bellyLightness: 4, skinCondition: 3, mood: 5))
        let swimming = CustomActivityKind(name: "水泳", createdDateTime: date)
        container.mainContext.insert(swimming)
        container.mainContext.insert(CustomActivityRecord(kindID: swimming.id, doneDateTime: date, minutes: 45))
        try container.mainContext.save()
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map(\.foodID) == ["food:mext-8-2023:06084"])
        #expect(try container.mainContext.fetch(FetchDescriptor<WalkRecord>()).map(\.minutes) == [30])
        #expect(try container.mainContext.fetch(FetchDescriptor<StoolRecord>()).map(\.form) == [.banana])
        #expect(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.mood) == [5])
        #expect(try container.mainContext.fetch(FetchDescriptor<CustomActivityKind>()).map(\.name) == ["水泳"])
        #expect(try container.mainContext.fetch(FetchDescriptor<CustomActivityRecord>()).map(\.minutes) == [45])
    }

    /// 入れ物の型の一覧は、`Kingram/Models/` の 6 つの記録の型ちょうど。
    @Test func recordModelTypesAreTheSixRecords() {
        #expect(
            Set(recordModelTypes.map { String(describing: $0) }) == [
                "MealRecord", "WalkRecord", "StoolRecord", "FeelingRecord", "CustomActivityKind", "CustomActivityRecord",
            ])
    }

    /// TestFlight に配布したビルド 1.0 (2) と同じ作り方 (版を持たない `Schema` に 4 つの記録の型) で端末に保存した記録を、今の版の入れ物で開くと、
    /// 4 つの記録がそのまま読め、足した 2 つの型の記録も入れて保存できる。
    @MainActor
    @Test func opensStoreSavedByDistributedBuild() throws {
        let url = URL.temporaryDirectory.appending(path: "ModelContainerTests-\(UUID().uuidString).store")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let distributedSchema = Schema([MealRecord.self, WalkRecord.self, StoolRecord.self, FeelingRecord.self])
            let writer = try ModelContainer(for: distributedSchema, configurations: ModelConfiguration(schema: distributedSchema, url: url))
            writer.mainContext.insert(MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06084", grams: 100))
            writer.mainContext.insert(WalkRecord(walkedDateTime: date, minutes: 30))
            writer.mainContext.insert(StoolRecord(passedDateTime: date, form: .banana))
            writer.mainContext.insert(FeelingRecord(feltDate: feltDate(dateTime: date, timeZone: .gmt), bellyLightness: 4, skinCondition: 3, mood: 5))
            try writer.mainContext.save()
        }
        // 入れ物を変数で持ち続ける (storesAndFetchesEveryRecordType と同じ理由)
        let container = try makeSharedModelContainer(sharedStoreURL: url)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map(\.grams) == [100])
        #expect(try container.mainContext.fetch(FetchDescriptor<WalkRecord>()).map(\.minutes) == [30])
        #expect(try container.mainContext.fetch(FetchDescriptor<StoolRecord>()).map(\.form) == [.banana])
        #expect(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.mood) == [5])
        let swimming = CustomActivityKind(name: "水泳", createdDateTime: date)
        container.mainContext.insert(swimming)
        container.mainContext.insert(CustomActivityRecord(kindID: swimming.id, doneDateTime: date, minutes: 45))
        try container.mainContext.save()
        #expect(try container.mainContext.fetch(FetchDescriptor<CustomActivityRecord>()).map(\.minutes) == [45])
    }
}
