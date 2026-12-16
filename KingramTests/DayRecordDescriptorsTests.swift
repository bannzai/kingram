import Foundation
import SwiftData
import Testing

@testable import Kingram

/// その日の記録だけを読む条件 (`dayMealsDescriptor`・`dayWalksDescriptor`・`dayStoolsDescriptor`) のテスト。
/// 腸内SNS の先読み (`GutPostPrefetcher`) と記録の画面 (`RecordDayList`) が、全部の日の記録ではなくこの条件で読む (issue #132)。
@MainActor
struct DayRecordDescriptorsTests {
    /// 日付の計算に使う暦。実行する端末の時間帯で結果が変わらないように東京に固定する
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    /// 読む日の区間 (東京の 2026 年 12 月 10 日)
    var day: DateInterval {
        dayInterval(date: calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!, calendar: calendar)
    }

    /// 前の日の終わり (始まりの 1 秒前)・その日の始まり・その日の日中 2 つ・次の日の始まり (終わりちょうど) の日時。
    /// 始まりを含み終わりを含まないことを、境目の両側で見分けるため
    var dateTimes: (previousDayEnd: Date, start: Date, morning: Date, evening: Date, nextDayStart: Date) {
        (day.start.addingTimeInterval(-1), day.start, day.start.addingTimeInterval(9 * 3_600), day.start.addingTimeInterval(20 * 3_600), day.end)
    }

    /// 前の日・その日・次の日に記録を入れた、端末に保存しない入れ物を返す。
    /// 食べたものとお通じは菌が旅立つ数を比べられるよう、ごぼう (食物繊維のある食材) を食べた後にお通じが 2 回ある日にする
    func makeContainerWithRecords() throws -> ModelContainer {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let burdockID = "food:mext-8-2023:06084"
        for (index, dateTime) in [dateTimes.previousDayEnd, dateTimes.start, dateTimes.morning, dateTimes.evening, dateTimes.nextDayStart].enumerated() {
            container.mainContext.insert(MealRecord(eatenDateTime: dateTime, foodID: burdockID, grams: Double(100 + index)))
            container.mainContext.insert(WalkRecord(walkedDateTime: dateTime, minutes: 10 + index))
        }
        for dateTime in [dateTimes.previousDayEnd, dateTimes.morning.addingTimeInterval(60), dateTimes.evening.addingTimeInterval(60), dateTimes.nextDayStart] {
            container.mainContext.insert(StoolRecord(passedDateTime: dateTime, form: .banana))
        }
        try container.mainContext.save()
        return container
    }

    /// 3 つの条件は、その日の始まりちょうどの記録を読み、前の日の終わりと次の日の始まりちょうどの記録を読まず、日時の順に返す。
    @Test func readsOnlyRecordsWithinDay() throws {
        // 入れ物を変数で持ち続ける (ModelContainerTests と同じ理由)
        let container = try makeContainerWithRecords()
        #expect(try container.mainContext.fetch(dayMealsDescriptor(interval: day)).map(\.eatenDateTime) == [dateTimes.start, dateTimes.morning, dateTimes.evening])
        #expect(try container.mainContext.fetch(dayWalksDescriptor(interval: day)).map(\.walkedDateTime) == [dateTimes.start, dateTimes.morning, dateTimes.evening])
        #expect(
            try container.mainContext.fetch(dayStoolsDescriptor(interval: day)).map(\.passedDateTime) == [
                dateTimes.morning.addingTimeInterval(60), dateTimes.evening.addingTimeInterval(60),
            ])
    }

    /// その日の記録だけから作った AI の投稿の依頼は、全部の日の記録から作った依頼と同じになる (先読みが読む記録をその日に絞っても、送る依頼は変わらない)。
    @Test func requestFromDayRecordsEqualsRequestFromAllRecords() throws {
        // 入れ物を変数で持ち続ける (ModelContainerTests と同じ理由)
        let container = try makeContainerWithRecords()
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        let context = container.mainContext
        let fromDayRecords = gutSNSPostRequest(
            meals: try context.fetch(dayMealsDescriptor(interval: day)), walks: try context.fetch(dayWalksDescriptor(interval: day)),
            stools: try context.fetch(dayStoolsDescriptor(interval: day)), day: day, master: master, tuning: tuning)
        #expect(
            fromDayRecords
                == gutSNSPostRequest(
                    meals: try context.fetch(FetchDescriptor<MealRecord>()), walks: try context.fetch(FetchDescriptor<WalkRecord>()),
                    stools: try context.fetch(FetchDescriptor<StoolRecord>()), day: day, master: master, tuning: tuning))
        // 比べた依頼が空でない (その日の記録が依頼に入っている) ことも確かめる。空どうしの比較では絞り方の誤りを見分けられないため
        #expect(fromDayRecords.meals.map(\.grams) == [101, 102, 103])
        #expect(fromDayRecords.walkMinutes == 11 + 12 + 13)
        #expect((fromDayRecords.stool?.departedCount ?? 0) > 0)
    }
}
