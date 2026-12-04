import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 記録を保存する入れ物のテスト。
struct ModelContainerTests {
    /// 端末に保存しない入れ物に、4 つの記録の型を 1 件ずつ入れて保存し、型ごとに 1 件ずつ読み出せる (入れ物の型の一覧に載せ忘れた型があると、入れる時か読む時に失敗する)。
    @MainActor
    @Test func storesAndFetchesEveryRecordType() throws {
        // 入れ物を変数で持ち続ける。mainContext だけを持つと、入れ物が先に解放されて読み書きの途中で止まる (仮説。CI で 1 回このテストが落ちた)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        container.mainContext.insert(MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06084", grams: 100))
        container.mainContext.insert(WalkRecord(walkedDateTime: date, minutes: 30))
        container.mainContext.insert(StoolRecord(passedDateTime: date, form: .banana))
        container.mainContext.insert(FeelingRecord(feltDate: feltDate(dateTime: date, timeZone: .gmt), bellyLightness: 4, skinCondition: 3, mood: 5))
        try container.mainContext.save()
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map(\.foodID) == ["food:mext-8-2023:06084"])
        #expect(try container.mainContext.fetch(FetchDescriptor<WalkRecord>()).map(\.minutes) == [30])
        #expect(try container.mainContext.fetch(FetchDescriptor<StoolRecord>()).map(\.form) == [.banana])
        #expect(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.mood) == [5])
    }

    /// 入れ物の型の一覧は、`Kingram/Models/` の 4 つの記録の型ちょうど。
    @Test func recordModelTypesAreTheFourRecords() {
        #expect(Set(recordModelTypes.map { String(describing: $0) }) == ["MealRecord", "WalkRecord", "StoolRecord", "FeelingRecord"])
    }
}
