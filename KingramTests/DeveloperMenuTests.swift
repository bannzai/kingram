import Foundation
import SwiftData
import Testing

@testable import Kingram

/// 開発者メニューの操作 (見本の記録の出し入れと調整値の上書き) のテスト。テストは開発者メニューのある DEBUG ビルドで動く。
@MainActor
struct DeveloperMenuTests {
    /// 見本を作る基準の時刻 (2027-01-15 08:00 UTC)。日付をまたぐ境目から離した時刻にした
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// 日の区切りを固定するための暦 (テストを動かす端末の時間帯に結果を左右させないため UTC)
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// テストごとに空の端末の設定を作る (アプリの端末の設定に触れないため)。
    private func makeEmptyDefaults() throws -> UserDefaults {
        let suiteName = "DeveloperMenuTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// 入れ物の中の、記録の種類ごとの件数 (食べたもの・歩いた・うんち・実感)。
    private func recordCounts(modelContext: ModelContext) throws -> [Int] {
        [
            try modelContext.fetchCount(FetchDescriptor<MealRecord>()),
            try modelContext.fetchCount(FetchDescriptor<WalkRecord>()),
            try modelContext.fetchCount(FetchDescriptor<StoolRecord>()),
            try modelContext.fetchCount(FetchDescriptor<FeelingRecord>()),
        ]
    }

    /// 見本の記録を 2 回入れても 1 組のまま。4 種類とも入り、食べたものと実感は今日から 6 日前までの 7 日に 1 日ずつある。
    @Test func insertingSampleRecordsTwiceKeepsOneSet() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let countsAfterFirst = try recordCounts(modelContext: container.mainContext)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        #expect(try recordCounts(modelContext: container.mainContext) == countsAfterFirst)
        #expect(countsAfterFirst.allSatisfy { $0 > 0 })
        let sevenDays = Set((0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) })
        #expect(Set(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map { calendar.startOfDay(for: $0.eatenDateTime) }) == sevenDays)
        #expect(Set(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.feltDate)) == sevenDays)
    }

    /// 見本を入れ直しても、利用者が入れた記録は残り、利用者が実感を付けた日には見本の実感を入れない (実感は 1 日 1 件)。
    @Test func insertingSampleRecordsKeepsUserRecords() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let today = calendar.startOfDay(for: now)
        let userMeal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 123)
        let userFeeling = FeelingRecord(feltDate: today, bellyLightness: 1, skinCondition: 1, mood: 1)
        container.mainContext.insert(userMeal)
        container.mainContext.insert(userFeeling)
        try container.mainContext.save()
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).contains { $0.id == userMeal.id })
        #expect(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).filter { $0.feltDate == today }.map(\.id) == [userFeeling.id])
    }

    /// UTC 以外の時間帯でも、見本の実感の日はその時間帯の年月日の UTC の 0 時になり (実感の日の決まり)、利用者が `saveFeeling` で付けた日には見本の実感を入れない。
    /// 基準の時刻 2027-01-15 08:00 UTC は東京で 17:00 のため、見本の 7 日は東京の 1 月 9 日から 15 日。
    @Test func sampleFeelingsUseFeltDateOfCalendarTimeZone() throws {
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let userFeltDate = try #require(ISO8601DateFormatter().date(from: "2027-01-15T00:00:00Z"))
        try saveFeeling(feltDate: userFeltDate, bellyLightness: 1, skinCondition: 1, mood: 1, context: container.mainContext)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: tokyoCalendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        let expectedFeltDates = try (9...15).map { try #require(ISO8601DateFormatter().date(from: String(format: "2027-01-%02dT00:00:00Z", $0))) }
        #expect(Set(feelings.map(\.feltDate)) == Set(expectedFeltDates))
        #expect(feelings.count == 7)
        #expect(feelings.filter { $0.feltDate == userFeltDate }.map(\.bellyLightness) == [1])
    }

    /// 見本を入れた後に利用者が見本の日の実感を付け直すと、見本を入れ直してもその実感は利用者の値のまま残り、その日の実感は 1 件のまま。
    @Test func userFeelingSavedOverSampleSurvivesReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        try saveFeeling(feltDate: today, bellyLightness: 1, skinCondition: 1, mood: 1, context: container.mainContext)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == today }.map(\.bellyLightness) == [1])
        #expect(feelings.count == 7)
        #expect(Set(feelings.map(\.id)).count == 7)
    }

    /// 日をまたいで入れ直しても、見本の実感は新しい直近 7 日の 1 組だけになる (前の日の見本は残らない)。
    @Test func reinsertingNextDayKeepsOneSetOfFeelings() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        try replaceSampleRecords(modelContext: container.mainContext, now: now.addingTimeInterval(86_400), calendar: calendar)
        #expect(Set(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).map(\.feltDate)) == Set(try (10...16).map { try #require(ISO8601DateFormatter().date(from: String(format: "2027-01-%02dT00:00:00Z", $0))) }))
        #expect(try container.mainContext.fetchCount(FetchDescriptor<FeelingRecord>()) == 7)
    }

    /// 利用者が今日 (2027-01-15) の実感を見本と同じ値 (2・3・3) で付け直し、翌日に入れ直すと、今日はまだ直近 7 日の中のため、
    /// 今日の実感は 2・3・3 の 1 件で、実感は全体で 7 件 (付け直した実感は利用者の実感として残り、その日には見本の実感を入れない)。
    @Test func feelingWithSampleValuesStaysSameWithinWindowAfterNextDayReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        try saveFeeling(feltDate: today, bellyLightness: 2, skinCondition: 3, mood: 3, context: container.mainContext)
        try replaceSampleRecords(modelContext: container.mainContext, now: now.addingTimeInterval(86_400), calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == today }.map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[2, 3, 3]])
        #expect(feelings.count == 7)
        #expect(Set(feelings.map(\.id)).count == 7)
    }

    /// 利用者が 6 日前 (2027-01-09) の見本の実感を 1・1・1 に付け直し、翌日に入れ直すと、その日は直近 7 日から外れても利用者の実感として残り、
    /// 見本の実感は新しい直近 7 日の 7 件 (合わせて 8 件、ID はぶつからない)。
    @Test func userFeelingOutsideNewWindowSurvivesNextDayReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let oldestDay = try #require(ISO8601DateFormatter().date(from: "2027-01-09T00:00:00Z"))
        try saveFeeling(feltDate: oldestDay, bellyLightness: 1, skinCondition: 1, mood: 1, context: container.mainContext)
        try replaceSampleRecords(modelContext: container.mainContext, now: now.addingTimeInterval(86_400), calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == oldestDay }.map(\.bellyLightness) == [1])
        #expect(feelings.filter { $0.id == sampleFeelingID(feltDate: $0.feltDate) }.count == 7)
        #expect(Set(feelings.map(\.id)).count == 8)
    }

    /// 利用者が 6 日前 (2027-01-09) の実感を見本と同じ値 (3・3・4) で付け直すと、その実感は見本の ID でなくなり、
    /// 翌日に入れ直してその日が直近 7 日から外れても、利用者の実感として 3・3・4 の 1 件で残る。見本の実感は新しい直近 7 日の 7 件 (合わせて 8 件)。
    @Test func feelingWithSampleValuesOutsideNewWindowSurvivesNextDayReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let oldestDay = try #require(ISO8601DateFormatter().date(from: "2027-01-09T00:00:00Z"))
        #expect([sampleFeelingValues(feltDate: oldestDay)].map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[3, 3, 4]])
        try saveFeeling(feltDate: oldestDay, bellyLightness: 3, skinCondition: 3, mood: 4, context: container.mainContext)
        #expect(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).filter { $0.feltDate == oldestDay }.map(\.id) != [sampleFeelingID(feltDate: oldestDay)])
        try replaceSampleRecords(modelContext: container.mainContext, now: now.addingTimeInterval(86_400), calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == oldestDay }.map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[3, 3, 4]])
        #expect(feelings.filter { $0.id == sampleFeelingID(feltDate: $0.feltDate) }.count == 7)
        #expect(Set(feelings.map(\.id)).count == 8)
    }

    /// saveFeeling が見本の ID のまま値を書き換えていた頃の保存データ (6 日前 2027-01-09 の見本の ID の実感が 1・1・1) は、
    /// 翌日に入れ直すと利用者の実感として新しい ID で残り、見本の実感は新しい直近 7 日の 7 件 (合わせて 8 件)。
    @Test func sampleIDFeelingWithChangedValuesFromOlderBuildSurvivesNextDayReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let oldestDay = try #require(ISO8601DateFormatter().date(from: "2027-01-09T00:00:00Z"))
        let sampleFeeling = try #require(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).first { $0.feltDate == oldestDay })
        sampleFeeling.bellyLightness = 1
        sampleFeeling.skinCondition = 1
        sampleFeeling.mood = 1
        try container.mainContext.save()
        try replaceSampleRecords(modelContext: container.mainContext, now: now.addingTimeInterval(86_400), calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == oldestDay }.map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[1, 1, 1]])
        #expect(feelings.filter { $0.feltDate == oldestDay }.map(\.id) != [sampleFeelingID(feltDate: oldestDay)])
        #expect(Set(feelings.map(\.id)).count == 8)
    }

    /// 見本を入れる前に利用者が今日 (2027-01-15) の実感を見本と同じ値 (2・3・3) で付けると、その記録は見本の ID でないため、
    /// 見本を 2 回入れても同じ ID のまま 1 件で残り、その日には見本の実感を入れない (値だけでは見本とみなさない)。
    @Test func userFeelingWithSampleValuesButOwnIDSurvivesReinsert() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let today = calendar.startOfDay(for: now)
        try saveFeeling(feltDate: today, bellyLightness: 2, skinCondition: 3, mood: 3, context: container.mainContext)
        let userFeelingID = try #require(try container.mainContext.fetch(FetchDescriptor<FeelingRecord>()).first?.id)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        let feelings = try container.mainContext.fetch(FetchDescriptor<FeelingRecord>())
        #expect(feelings.filter { $0.feltDate == today }.map(\.id) == [userFeelingID])
        #expect(feelings.count == 7)
    }

    /// 見本の実感の値は日だけで決まる: 2027-01-15 は 2・3・3、その翌日は 3・3・4 (いつ見本を入れても同じ)。
    @Test func sampleFeelingValuesDependOnlyOnDay() throws {
        let day = try #require(ISO8601DateFormatter().date(from: "2027-01-15T00:00:00Z"))
        #expect([sampleFeelingValues(feltDate: day)].map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[2, 3, 3]])
        #expect([sampleFeelingValues(feltDate: day.addingTimeInterval(86_400))].map { [$0.bellyLightness, $0.skinCondition, $0.mood] } == [[3, 3, 4]])
    }

    /// 開発者メニューの操作が成功すると表示する失敗の理由は無く、投げると「失敗: 」で始まる理由を返す。
    @Test func developerMenuErrorMessageReportsFailure() {
        /// テストで投げる失敗
        struct ExpectedFailure: Error {}
        #expect(developerMenuErrorMessage(operation: {}, reloadWidgets: {}) == nil)
        #expect(developerMenuErrorMessage(operation: { throw ExpectedFailure() }, reloadWidgets: {}) == "失敗: ExpectedFailure()")
    }

    /// 開発者メニューの操作の後は、成功しても失敗しても Widget に描き直しを 1 回頼む (記録か調整値が変わり得るため)。
    @Test func developerMenuOperationRequestsWidgetReload() {
        /// テストで投げる失敗
        struct ExpectedFailure: Error {}
        var reloadCount = 0
        _ = developerMenuErrorMessage(operation: {}, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 1)
        _ = developerMenuErrorMessage(operation: { throw ExpectedFailure() }, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 2)
    }

    /// 集めた菌の数の文字は、同梱のデータを読めた時は「<数> 匹」、読めなかった時は「同梱のデータを読めない」。
    @Test func collectedBacteriaTextShowsCountOrUnreadableMaster() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let tuning = try loadTuning(defaults: makeEmptyDefaults())
        let samples = makeSampleRecords(now: now, calendar: calendar)
        let expected = collectedBacteria(
            meals: samples.meals, stools: samples.stools,
            interval: DateInterval(start: try #require(calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))), end: try #require(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)))), master: master, tuning: tuning
        ).values.reduce(0, +)
        #expect(expected > 0)
        #expect(developerMenuCollectedBacteriaText(meals: samples.meals, stools: samples.stools, master: master, tuning: tuning, now: now, calendar: calendar) == "\(Int(expected.rounded())) 匹")
        #expect(developerMenuCollectedBacteriaText(meals: samples.meals, stools: samples.stools, master: nil, tuning: tuning, now: now, calendar: calendar) == "同梱のデータを読めない")
        #expect(developerMenuCollectedBacteriaText(meals: [], stools: [], master: master, tuning: tuning, now: now, calendar: calendar) == "0 匹")
    }

    /// 記録を全部消すと、見本も利用者が入れた記録も、4 種類とも 0 件になる。
    @Test func deletingAllRecordsLeavesNothing() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        container.mainContext.insert(MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100))
        try replaceSampleRecords(modelContext: container.mainContext, now: now, calendar: calendar)
        try deleteAllRecords(modelContext: container.mainContext)
        #expect(try recordCounts(modelContext: container.mainContext) == [0, 0, 0, 0])
    }

    /// 見本の食べたものの食材は、全て同梱の Master.json にあり、育菌か補菌の印の付いた食材を含む (集めた菌が 0 にならない)。
    @Test func sampleMealsUseBundledFoods() throws {
        let foodsByID = Dictionary(uniqueKeysWithValues: try loadBundledJSON(type: Master.self, resource: "Master").foods.map { ($0.id, $0) })
        let meals = makeSampleRecords(now: now, calendar: calendar).meals
        #expect(meals.allSatisfy { foodsByID[$0.foodID] != nil })
        #expect(meals.contains { foodsByID[$0.foodID]?.role == .grow })
        #expect(meals.contains { foodsByID[$0.foodID]?.role == .add })
    }

    /// 開発者メニューの調整値の行は、`Tuning` の全てのプロパティちょうど (調整値を足した時に行を足し忘れると落ちる)。
    @Test func tuningFieldsCoverEveryTuningProperty() throws {
        #expect(Set(tuningFields.map(\.id)) == Set(try tuningDictionary(tuning: loadTuning(defaults: makeEmptyDefaults())).keys))
        #expect(tuningFields.count == Set(tuningFields.map(\.id)).count)
    }

    /// 各行の値の範囲は、同梱の既定値を含む (既定値のまま開いた時に、行が範囲の外の値を持たない)。
    @Test func tuningFieldRangesContainBundledDefaults() throws {
        let tuning = try loadTuning(defaults: makeEmptyDefaults())
        for field in tuningFields {
            switch field.kind {
            case .double(let keyPath, _, let range):
                #expect(range(tuning).contains(tuning[keyPath: keyPath]), "\(field.id)")
            case .int(let keyPath, _, let range):
                #expect(range(tuning).contains(tuning[keyPath: keyPath]), "\(field.id)")
            }
        }
    }

    /// 各行の値を範囲の下限と上限にして上書きを書いても、読み直した調整値はその値になる (Stepper が端まで動かしても読み込みが失敗しない)。
    /// 菌が 1 往復する秒数は、下限を今の上限まで上げた時と、上限を今の下限まで下げた時を確かめる。
    @Test func writingRangeEndsKeepsTuningReadable() throws {
        let defaults = try makeEmptyDefaults()
        let bundled = try loadTuning(defaults: defaults)
        for field in tuningFields {
            switch field.kind {
            case .double(let keyPath, _, let range):
                for end in [range(bundled).lowerBound, range(bundled).upperBound] {
                    var tuning = bundled
                    tuning[keyPath: keyPath] = end
                    try writeTuningOverrides(tuning: tuning, defaults: defaults)
                    #expect(try loadTuning(defaults: defaults) == tuning, "\(field.id) = \(end)")
                    #expect(tuning.wiggleSecondsLowerBound <= tuning.wiggleSecondsUpperBound, "\(field.id) = \(end)")
                }
            case .int(let keyPath, _, let range):
                for end in [range(bundled).lowerBound, range(bundled).upperBound] {
                    var tuning = bundled
                    tuning[keyPath: keyPath] = end
                    try writeTuningOverrides(tuning: tuning, defaults: defaults)
                    #expect(try loadTuning(defaults: defaults) == tuning, "\(field.id) = \(end)")
                }
            }
        }
    }

    /// 上書きには既定値と違う調整値だけを書き、整数の調整値は整数のまま書く。書いた後に読むと、書いた調整値になる。
    @Test func writingOverridesKeepsOnlyChangedValues() throws {
        let defaults = try makeEmptyDefaults()
        var tuning = try loadTuning(defaults: defaults)
        tuning.bacteriaPerFiberGram = 5.5
        tuning.drawnBacteriaLimit = 300
        try writeTuningOverrides(tuning: tuning, defaults: defaults)
        let overrides = try #require(defaults.dictionary(forKey: tuningOverridesDefaultsKey))
        #expect(Set(overrides.keys) == ["bacteriaPerFiberGram", "drawnBacteriaLimit"])
        #expect(overrides["drawnBacteriaLimit"] as? Int == 300)
        #expect(try loadTuning(defaults: defaults) == tuning)
    }

    /// 既定値と同じ調整値を書くと上書きは消え、既定値に戻すと上書きが消えて既定値を読む。
    @Test func writingDefaultsOrResettingRemovesOverrides() throws {
        let defaults = try makeEmptyDefaults()
        let bundled = try loadTuning(defaults: defaults)
        var tuning = bundled
        tuning.stoolDepartureRatio = 0.5
        try writeTuningOverrides(tuning: tuning, defaults: defaults)
        try writeTuningOverrides(tuning: bundled, defaults: defaults)
        #expect(defaults.object(forKey: tuningOverridesDefaultsKey) == nil)
        try writeTuningOverrides(tuning: tuning, defaults: defaults)
        removeTuningOverrides(defaults: defaults)
        #expect(try loadTuning(defaults: defaults) == bundled)
    }

    /// 開発者メニューで「食物繊維 1 g あたりに集まる菌の数」を上書きして読み直すと、アプリ全体が見る調整値で求めた集めた菌の数が増える。
    @Test func overridingTuningChangesCollectedBacteria() throws {
        let defaults = try makeEmptyDefaults()
        let store = try TuningStore(defaults: defaults)
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let samples = makeSampleRecords(now: now, calendar: calendar)
        /// 今の調整値で求めた、見本の記録で集めた菌の数の合計
        func total() -> Double {
            collectedBacteria(meals: samples.meals, stools: samples.stools, interval: DateInterval(start: .distantPast, end: .distantFuture), master: master, tuning: store.tuning).values.reduce(0, +)
        }
        let before = total()
        var tuning = store.tuning
        tuning.bacteriaPerFiberGram += 4
        try writeTuningOverrides(tuning: tuning, defaults: defaults)
        try store.reload()
        #expect(store.tuning.bacteriaPerFiberGram == tuning.bacteriaPerFiberGram)
        #expect(total() > before)
    }

    /// 開発者メニューで「量を入れずに記録した食べたもの 1 件で、関わる菌 1 種類ごとに集まる菌の数」を上書きして読み直すと、量の無い食べたものの菌の数が変わり、
    /// 既定値に戻す操作 (上書きを消して読み直す) で元の数に戻る。
    @Test func overridingTuningForMealWithoutGramsChangesItsBacteriaAndResetRestores() throws {
        let defaults = try makeEmptyDefaults()
        let store = try TuningStore(defaults: defaults)
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let meal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: nil)
        /// 今の調整値で求めた、量の無いごぼうで集まる菌の数の合計
        func total() -> Double {
            collectedBacteria(meal: meal, master: master, tuning: store.tuning).values.reduce(0, +)
        }
        // 6: 同梱のデータでごぼうからたどれる菌の種類の数 × 既定値の 1 匹
        #expect(total() == 6)
        var tuning = store.tuning
        tuning.bacteriaPerBacteriumOfMealWithoutGrams = 3
        try writeTuningOverrides(tuning: tuning, defaults: defaults)
        try store.reload()
        #expect(total() == 18)
        removeTuningOverrides(defaults: defaults)
        try store.reload()
        #expect(total() == 6)
    }

    /// 見本の実感の ID は日ごとに違い、同じ日なら同じで、ほかの見本の記録の ID とぶつからない。
    @Test func sampleFeelingIDsAreStablePerDayAndDistinctFromOtherSamples() throws {
        let day = try #require(ISO8601DateFormatter().date(from: "2027-01-15T00:00:00Z"))
        #expect(sampleFeelingID(feltDate: day) == sampleFeelingID(feltDate: day))
        #expect(sampleFeelingID(feltDate: day) != sampleFeelingID(feltDate: day.addingTimeInterval(86_400)))
        #expect(!Set((0..<400).map { sampleRecordID(sampleIndex: $0) }).contains(sampleFeelingID(feltDate: day)))
    }

    /// 見本の記録の ID は番号ごとに違い、同じ番号なら同じ。
    @Test func sampleRecordIDsAreStablePerIndex() {
        #expect(sampleRecordID(sampleIndex: 3) == sampleRecordID(sampleIndex: 3))
        #expect(Set((0..<400).map { sampleRecordID(sampleIndex: $0) }).count == 400)
    }
}
