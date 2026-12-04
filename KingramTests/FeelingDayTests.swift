import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 実感の日の持ち方と、1 日 1 件の保存のテスト。
struct FeelingDayTests {
    /// UTC より東の地域 (東京。UTC+9)
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// UTC より西の地域 (ロサンゼルス。12 月は UTC-8)
    let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

    /// 2026-12-04T00:00:00Z
    let utcMidnightOfDecember4 = Date(timeIntervalSince1970: 1_796_342_400)
    /// 2026-12-05T00:00:00Z
    let utcMidnightOfDecember5 = Date(timeIntervalSince1970: 1_796_428_800)
    /// 2026-12-06T00:00:00Z
    let utcMidnightOfDecember6 = Date(timeIntervalSince1970: 1_796_515_200)

    /// 同じ時刻 2026-12-04T15:30Z は、東京では 12 月 5 日 0 時 30 分、ロサンゼルスでは 12 月 4 日 7 時 30 分。それぞれの地域の年月日の UTC の 0 時になる。
    @Test func eachTimeZoneGivesItsLocalDate() {
        let instant = Date(timeIntervalSince1970: 1_796_398_200)
        #expect(feltDate(dateTime: instant, timeZone: tokyo) == utcMidnightOfDecember5)
        #expect(feltDate(dateTime: instant, timeZone: losAngeles) == utcMidnightOfDecember4)
    }

    /// 東京の 12 月 5 日の 0 時 0 分 (2026-12-04T15:00Z) と 23 時 59 分 (2026-12-05T14:59Z) は同じ日、その次の分は次の日になる。
    @Test func startAndEndOfLocalDayGiveSameDate() {
        #expect(feltDate(dateTime: Date(timeIntervalSince1970: 1_796_396_400), timeZone: tokyo) == utcMidnightOfDecember5)
        #expect(feltDate(dateTime: Date(timeIntervalSince1970: 1_796_482_740), timeZone: tokyo) == utcMidnightOfDecember5)
        #expect(feltDate(dateTime: Date(timeIntervalSince1970: 1_796_482_800), timeZone: tokyo) == utcMidnightOfDecember6)
    }

    /// 東京の 12 月 5 日 22 時に付け、ロサンゼルスへ移った後の 12 月 5 日 10 時に付け直すと、同じ日の 1 件が書き換わる (ID は変わらない)。
    @MainActor
    @Test func resavingOnSameLocalDateAfterTimeZoneChangeKeepsOneRecord() throws {
        // 入れ物を変数で持ち続ける。mainContext だけを持つと、入れ物が先に解放されて読み書きの途中で止まる (ModelContainerTests と同じ)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try saveFeeling(
            feltDate: feltDate(dateTime: Date(timeIntervalSince1970: 1_796_475_600), timeZone: tokyo),
            bellyLightness: 2, skinCondition: 2, mood: 2, context: container.mainContext)
        let firstID = try #require(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).first?.id)
        try saveFeeling(
            feltDate: feltDate(dateTime: Date(timeIntervalSince1970: 1_796_493_600), timeZone: losAngeles),
            bellyLightness: 5, skinCondition: 4, mood: 3, context: container.mainContext)
        let records = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(records.count == 1)
        #expect(records.first?.id == firstID)
        #expect(records.first?.feltDate == utcMidnightOfDecember5)
        #expect(records.map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[5, 4, 3]])
    }

    /// 別の日に付けると、日ごとに 1 件ずつになる。
    @MainActor
    @Test func savingOnDifferentDatesAddsRecords() throws {
        // 入れ物を変数で持ち続ける (上のテストと同じ理由)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try saveFeeling(feltDate: utcMidnightOfDecember5, bellyLightness: 3, skinCondition: 3, mood: 3, context: container.mainContext)
        try saveFeeling(feltDate: utcMidnightOfDecember6, bellyLightness: 4, skinCondition: 4, mood: 4, context: container.mainContext)
        #expect(Set(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.feltDate)) == [utcMidnightOfDecember5, utcMidnightOfDecember6])
    }
}
