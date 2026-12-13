import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 利用者が足す活動の種類の名前の判定と、種類を消す処理のテスト。
struct CustomActivityKindTests {
    /// 名前は前後の空白を除いて返す。空白だけ・空は足さない。
    @Test func nameIsTrimmedAndBlankIsRejected() {
        #expect(customActivityKindNameToSave(isSaved: false, text: "  水泳 ", existingNames: []) == "水泳")
        #expect(customActivityKindNameToSave(isSaved: false, text: "   ", existingNames: []) == nil)
        #expect(customActivityKindNameToSave(isSaved: false, text: "", existingNames: []) == nil)
    }

    /// 20 文字までは足せて、21 文字は足さない (上限の境界の両側)。
    @Test func nameUpToTwentyCharactersIsAccepted() {
        #expect(customActivityKindNameToSave(isSaved: false, text: String(repeating: "あ", count: 20), existingNames: []) == String(repeating: "あ", count: 20))
        #expect(customActivityKindNameToSave(isSaved: false, text: String(repeating: "あ", count: 21), existingNames: []) == nil)
    }

    /// 足してある種類と同じ名前と、歩いた記録の区切りと同じ名前は足さない。似ているが違う名前は足せる。
    @Test func duplicateNamesAreRejected() {
        #expect(customActivityKindNameToSave(isSaved: false, text: "水泳", existingNames: ["水泳"]) == nil)
        #expect(customActivityKindNameToSave(isSaved: false, text: "水泳2", existingNames: ["水泳"]) == "水泳2")
        #expect(customActivityKindNameToSave(isSaved: false, text: "歩いた時間", existingNames: []) == nil)
        #expect(customActivityKindNameToSave(isSaved: false, text: "歩いた", existingNames: []) == "歩いた")
    }

    /// 一度保存した画面では、足せる名前でも nil (閉じる動きの間にもう一度押されても 2 つ足さない)。
    @Test func savedSheetDoesNotAddAgain() {
        #expect(customActivityKindNameToSave(isSaved: true, text: "水泳", existingNames: []) == nil)
    }

    /// 種類を消すと、その種類と記録が消え、ほかの種類と記録・歩いた記録は残る。
    @MainActor
    @Test func deletingKindDeletesOnlyItsRecords() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let swimming = CustomActivityKind(name: "水泳", createdDateTime: date)
        let yoga = CustomActivityKind(name: "ヨガ", createdDateTime: date)
        container.mainContext.insert(swimming)
        container.mainContext.insert(yoga)
        container.mainContext.insert(CustomActivityRecord(kindID: swimming.id, doneDateTime: date, minutes: 30))
        container.mainContext.insert(CustomActivityRecord(kindID: swimming.id, doneDateTime: date, minutes: 20))
        container.mainContext.insert(CustomActivityRecord(kindID: yoga.id, doneDateTime: date, minutes: 15))
        container.mainContext.insert(WalkRecord(walkedDateTime: date, minutes: 40))
        try container.mainContext.save()

        try deleteCustomActivityKind(kind: swimming, context: container.mainContext)

        #expect(try container.mainContext.fetch(FetchDescriptor<CustomActivityKind>()).map(\.name) == ["ヨガ"])
        #expect(try container.mainContext.fetch(FetchDescriptor<CustomActivityRecord>()).map(\.minutes) == [15])
        #expect(try container.mainContext.fetch(FetchDescriptor<WalkRecord>()).map(\.minutes) == [40])
    }

    /// 保存に失敗した時は投げる (画面はログに残す)。
    @MainActor
    @Test func deletingKindThrowsWhenSaveFails() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let swimming = CustomActivityKind(name: "水泳", createdDateTime: Date(timeIntervalSince1970: 1_800_000_000))
        container.mainContext.insert(swimming)
        try container.mainContext.save()
        #expect(throws: CustomActivityKindTestError.self) {
            try deleteCustomActivityKind(kind: swimming, context: container.mainContext) { _ in throw CustomActivityKindTestError.saveFailed }
        }
    }
}

/// テストで保存を失敗させるための誤り
enum CustomActivityKindTestError: Error {
    /// 保存に失敗した
    case saveFailed
}
