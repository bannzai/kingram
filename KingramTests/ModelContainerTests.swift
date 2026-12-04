import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 記録を保存する入れ物のテスト。
struct ModelContainerTests {
    /// 端末に保存しない入れ物に、4 つの記録の型を 1 件ずつ入れて保存し、型ごとに 1 件ずつ読み出せる (入れ物の型の一覧に載せ忘れた型があると、入れる時か読む時に失敗する)。
    @MainActor
    @Test func storesAndFetchesEveryRecordType() throws {
        let context = try makeModelContainer(isStoredInMemoryOnly: true).mainContext
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        context.insert(MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06084", grams: 100))
        context.insert(WalkRecord(walkedDateTime: date, minutes: 30))
        context.insert(StoolRecord(passedDateTime: date, form: .banana))
        context.insert(FeelingRecord(feltDate: date, bellyLightness: 4, skinCondition: 3, mood: 5))
        try context.save()
        #expect(try context.fetch(FetchDescriptor<MealRecord>()).map(\.foodID) == ["food:mext-8-2023:06084"])
        #expect(try context.fetch(FetchDescriptor<WalkRecord>()).map(\.minutes) == [30])
        #expect(try context.fetch(FetchDescriptor<StoolRecord>()).map(\.form) == [.banana])
        #expect(try context.fetch(FetchDescriptor<FeelingRecord>()).map(\.mood) == [5])
    }

    /// 入れ物の型の一覧は、`Kingram/Models/` の 4 つの記録の型ちょうど。
    @Test func recordModelTypesAreTheFourRecords() {
        #expect(Set(recordModelTypes.map { ObjectIdentifier($0) }) == Set([MealRecord.self, WalkRecord.self, StoolRecord.self, FeelingRecord.self].map { ObjectIdentifier($0 as any PersistentModel.Type) }))
    }
}
