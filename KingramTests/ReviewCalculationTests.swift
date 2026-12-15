import Foundation
import Testing

@testable import Kingram

/// ふりかえりの画面が日ごとの列とまとめに出す数の計算のテスト。期待値は、テストのための小さな同梱のデータから手で数えた値。
@MainActor
struct ReviewCalculationTests {
    /// 線: 育菌の食材 (100 g あたり食物繊維 5 g) → n1 → b1・b2、補菌の食材 (100 g あたり食物繊維 2 g) → n2 → b3。
    let master = Master(
        foods: [
            Food(id: "food:test:grow", name: "育菌の食材", fiberGramsPer100g: 5, role: .grow, nutrientIDs: ["n1"], isCommon: true),
            Food(id: "food:test:add", name: "補菌の食材", fiberGramsPer100g: 2, role: .add, nutrientIDs: ["n2"], isCommon: true),
        ],
        nutrients: [
            Nutrient(id: "n1", name: "栄養素 1", bacteriumIDs: ["b1", "b2"]),
            Nutrient(id: "n2", name: "栄養素 2", bacteriumIDs: ["b3"]),
        ],
        bacteria: [
            Bacterium(id: "b1", name: "菌 1", colorHex: "#000000", shape: .rod, metaboliteIDs: []),
            Bacterium(id: "b2", name: "菌 2", colorHex: "#000000", shape: .rod, metaboliteIDs: []),
            Bacterium(id: "b3", name: "菌 3", colorHex: "#000000", shape: .rod, metaboliteIDs: []),
        ],
        metabolites: [],
        effects: []
    )

    /// 日の境目を日本時間で決める calendar。端末の設定によらず同じ結果にするため、時間帯を固定する
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    /// 計算に効く調整値を手で数えやすい値にした調整値。数は Tuning.json の既定値と同じ。
    func makeTuning(lookbackDaysBeforeStool: Int = 3) -> Tuning {
        Tuning(
            bacteriaPerFiberGram: 4,
            bacteriaPerTenGramsOfAddFood: 0.7,
            bacteriaPerBacteriumOfMealWithoutGrams: 1,
            stoolDepartureRatio: 0.3,
            lookbackDaysBeforeStool: lookbackDaysBeforeStool,
            drawnBacteriaLimit: 200,
            bacteriumScale: 1,
            wiggleSecondsLowerBound: 2.5,
            wiggleSecondsUpperBound: 6.5,
            gutPostsPerOpen: 12,
            widgetDrawnBacteriaLimit: 60,
            widgetBacteriumScale: 2,
            connectionDimmedNodeOpacity: 0.35
        )
    }

    /// 日本時間の 2026 年 12 月 `day` 日 (11 月の日は 0 以下で、0 が 11/30) の `hour` 時 `minute` 分 `second` 秒。
    func december(day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    /// 2026/12/5 の 1 日。
    var december5: DateInterval { dayInterval(date: december(day: 5, hour: 15), calendar: calendar) }

    /// Double の丸めの誤差を吸収して比べる。0.000001: 画面に出す数 (g は小数 1 桁、匹は整数) より十分小さい幅
    func expectClose(actual: Double, expected: Double, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(actual - expected) < 0.000001, "\(actual) != \(expected)", sourceLocation: sourceLocation)
    }

    // MARK: - 並べる日

    /// 12/5 の 15 時の「1 週間」(`oneWeekInterval`) の日は、11/29 から 12/5 の各日の 0 時の 7 日。
    @Test func sevenDaysEndingTodayStartAtMidnightOldestFirst() {
        #expect(daysInInterval(interval: oneWeekInterval(now: december(day: 5, hour: 15), calendar: calendar), calendar: calendar) == (-1...5).map { december(day: $0) })
    }

    /// 0 時が無い日がある地域 (チリのサンティアゴ。2026/9/6 は 0 時から夏時間で 1 時になる) でも、各日はその日の startOfDay で、
    /// その日より後の日も 0 時になる (背景を敷く日 consecutiveDays と一致する)。
    @Test func daysInIntervalUsesStartOfDayAcrossDaylightSavingStart() {
        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        let days = daysInInterval(interval: oneWeekInterval(now: santiago.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12))!, calendar: santiago), calendar: santiago)
        #expect(days.count == 7)
        #expect(days == days.map { santiago.startOfDay(for: $0) })
        #expect(Array(days.suffix(3)) == consecutiveDays(lastDay: days[6], count: 3, calendar: santiago))
        // 0 時が無い 9/6 を含む N 日も、背景を敷く日と表の日が一致する
        #expect(Array(days[1...5]) == consecutiveDays(lastDay: days[5], count: 5, calendar: santiago))
    }

    /// 期間が空の時は日も無い。期間の途中から始まる時は、始まりの日の 0 時から数える。
    @Test func daysInIntervalHandlesEmptyAndMidDayStart() {
        #expect(daysInInterval(interval: DateInterval(start: december(day: 5), duration: 0), calendar: calendar).isEmpty)
        #expect(daysInInterval(interval: DateInterval(start: december(day: 4, hour: 12), end: december(day: 6)), calendar: calendar) == [december(day: 4), december(day: 5)])
    }

    /// consecutiveDays は、指定した日で終わる日を古い順に返す (まとめの N 日に使う)。12/5 で終わる 3 日は 12/3〜12/5。
    @Test func consecutiveDaysEndOnTheGivenDay() {
        #expect(consecutiveDays(lastDay: december(day: 5, hour: 15), count: 3, calendar: calendar) == [december(day: 3), december(day: 4), december(day: 5)])
    }

    /// 日数が 0 以下の時は空。
    @Test func zeroOrNegativeCountReturnsNoDays() {
        #expect(consecutiveDays(lastDay: december(day: 5), count: 0, calendar: calendar).isEmpty)
        #expect(consecutiveDays(lastDay: december(day: 5), count: -1, calendar: calendar).isEmpty)
    }

    /// 1 日は、その日の 0 時以上、翌日の 0 時未満。
    @Test func dayIntervalIsFromMidnightToNextMidnight() {
        #expect(december5 == DateInterval(start: december(day: 5), end: december(day: 6)))
    }

    // MARK: - 日ごとの数

    /// 食物繊維の量は、その日に食べたものの合計。0 時ちょうどはその日に入り、前の日の 23:59:59 は入らない。同梱のデータに無い食材は 0 g。
    /// 12/5: 育菌の食材 200 g (10 g) + 補菌の食材 50 g (1 g) = 11 g。
    @Test func fiberGramsSumsTheDayMealsOnly() {
        let meals = [
            MealRecord(eatenDateTime: december(day: 5), foodID: "food:test:grow", grams: 200),
            MealRecord(eatenDateTime: december(day: 5, hour: 19), foodID: "food:test:add", grams: 50),
            MealRecord(eatenDateTime: december(day: 5, hour: 20), foodID: "food:test:removed", grams: 300),
            MealRecord(eatenDateTime: december(day: 4, hour: 23, minute: 59, second: 59), foodID: "food:test:grow", grams: 100),
            MealRecord(eatenDateTime: december(day: 6), foodID: "food:test:grow", grams: 100),
        ]
        expectClose(actual: fiberGrams(meals: meals, interval: december5, master: master), expected: 11)
        expectClose(actual: fiberGrams(meals: meals, interval: dayInterval(date: december(day: 4), calendar: calendar), master: master), expected: 5)
    }

    /// 量を入れずに記録した食べたものは、食物繊維の合計に数えない。集めた菌の数には、たどれる菌ごとに調整値の 1 匹を足す。
    /// 12/5: 育菌の食材 200 g (10 g・40 匹) + 量の無い育菌の食材 (0 g・b1・b2 に 1 匹ずつ) = 10 g・42 匹。
    @Test func mealWithoutGramsIsNotCountedInFiberButCollectsBacteria() {
        let meals = [
            MealRecord(eatenDateTime: december(day: 5, hour: 8), foodID: "food:test:grow", grams: 200),
            MealRecord(eatenDateTime: december(day: 5, hour: 12), foodID: "food:test:grow", grams: nil),
        ]
        expectClose(actual: fiberGrams(meals: meals, interval: december5, master: master), expected: 10)
        expectClose(actual: collectedBacteriaTotal(meals: meals, stools: [], interval: december5, master: master, tuning: makeTuning()), expected: 42)
        expectClose(
            actual: lookbackAverageFiberGrams(meals: meals, stoolDay: december(day: 5), lookbackDays: 1, master: master, calendar: calendar), expected: 10)
    }

    /// 記録の無い日は、どの数も 0 で、お通じと実感は無い。
    @Test func emptyDayHasZeroAndNothing() {
        expectClose(actual: fiberGrams(meals: [], interval: december5, master: master), expected: 0)
        expectClose(actual: collectedBacteriaTotal(meals: [], stools: [], interval: december5, master: master, tuning: makeTuning()), expected: 0)
        #expect(walkMinutes(walks: [], interval: december5) == 0)
        #expect(stoolsInInterval(stools: [], interval: december5).isEmpty)
        #expect(feelingOfDay(feelings: [], day: december(day: 5), calendar: calendar) == nil)
    }

    /// 集めた菌は、その日の記録を時刻の順にたどった全ての菌の合計で、その日のお通じの旅立ちを引く。
    /// 8 時に育菌の食材 200 g (食物繊維 10 g → 40 匹)、9 時のお通じで 3 割が旅立って 28 匹、10 時に補菌の食材 50 g (3.5 匹) → 31.5 匹。
    /// 前の日の記録とお通じは数えない。
    @Test func collectedBacteriaTotalSumsAllBacteriaOfTheDayAfterDeparture() {
        expectClose(
            actual: collectedBacteriaTotal(
                meals: [
                    MealRecord(eatenDateTime: december(day: 5, hour: 8), foodID: "food:test:grow", grams: 200),
                    MealRecord(eatenDateTime: december(day: 5, hour: 10), foodID: "food:test:add", grams: 50),
                    MealRecord(eatenDateTime: december(day: 4, hour: 12), foodID: "food:test:grow", grams: 100),
                ],
                stools: [
                    StoolRecord(passedDateTime: december(day: 5, hour: 9), form: .banana),
                    StoolRecord(passedDateTime: december(day: 4, hour: 13), form: .hard),
                ],
                interval: december5,
                master: master,
                tuning: makeTuning()
            ),
            expected: 31.5
        )
    }

    /// 歩いた時間は、その日の記録の合計。翌日の 0 時の記録は入らない。
    @Test func walkMinutesSumsTheDayWalks() {
        #expect(
            walkMinutes(
                walks: [
                    WalkRecord(walkedDateTime: december(day: 5, hour: 7), minutes: 30),
                    WalkRecord(walkedDateTime: december(day: 5, hour: 18), minutes: 15),
                    WalkRecord(walkedDateTime: december(day: 6), minutes: 40),
                ],
                interval: december5
            ) == 45)
    }

    /// 1 日に 2 回のお通じは、両方を時刻の順に返す。前の日のお通じは入らない。
    @Test func twoStoolsInOneDayAreReturnedInTimeOrder() {
        #expect(
            stoolsInInterval(
                stools: [
                    StoolRecord(passedDateTime: december(day: 5, hour: 21), form: .banana),
                    StoolRecord(passedDateTime: december(day: 5, hour: 7), form: .hard),
                    StoolRecord(passedDateTime: december(day: 4, hour: 22), form: .watery),
                ],
                interval: december5
            ).map(\.form) == [.hard, .banana])
    }

    /// 実感は、`feltDate` (記録した日の年月日の UTC の 0 時) がその日のものを返す。その日の別の時刻から引いても同じ。
    @Test func feelingMatchesByFeltDate() {
        let feelings = [
            FeelingRecord(feltDate: feltDate(dateTime: december(day: 4), timeZone: calendar.timeZone), bellyLightness: 2, skinCondition: 2, mood: 2),
            FeelingRecord(feltDate: feltDate(dateTime: december(day: 5), timeZone: calendar.timeZone), bellyLightness: 4, skinCondition: 3, mood: 5),
        ]
        #expect(feelingOfDay(feelings: feelings, day: december(day: 5, hour: 15), calendar: calendar)?.mood == 5)
        #expect(feelingOfDay(feelings: feelings, day: december(day: 4, hour: 23), calendar: calendar)?.mood == 2)
        #expect(feelingOfDay(feelings: feelings, day: december(day: 3), calendar: calendar) == nil)
    }

    /// UTC より西の地域 (ニューヨーク) でも、実感は記録した日に出る。`feltDate` の UTC の 0 時は、その地域の時刻では前の日の夜に当たるため、暦の「同じ日か」で比べると前の日にずれる。
    @Test func feelingMatchesTheRecordedDayWestOfUTC() {
        var newYorkCalendar = Calendar(identifier: .gregorian)
        newYorkCalendar.timeZone = TimeZone(identifier: "America/New_York")!
        let december5Noon = newYorkCalendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!
        let feelings = [FeelingRecord(feltDate: feltDate(dateTime: december5Noon, timeZone: newYorkCalendar.timeZone), bellyLightness: 4, skinCondition: 4, mood: 4)]
        #expect(feelingOfDay(feelings: feelings, day: december5Noon, calendar: newYorkCalendar)?.mood == 4)
        #expect(feelingOfDay(feelings: feelings, day: newYorkCalendar.date(byAdding: .day, value: -1, to: december5Noon)!, calendar: newYorkCalendar) == nil)
    }

    // MARK: - お通じまでの N 日間

    /// お通じの日 12/5 までの記録。12/2 に 20 g (80 匹)、12/3 に 5 g (20 匹)、12/4 に 3 g (12 匹)、12/5 に 10 g (40 匹)。
    var lookbackMeals: [MealRecord] {
        [
            MealRecord(eatenDateTime: december(day: 2, hour: 12), foodID: "food:test:grow", grams: 400),
            MealRecord(eatenDateTime: december(day: 3, hour: 12), foodID: "food:test:grow", grams: 100),
            MealRecord(eatenDateTime: december(day: 4, hour: 12), foodID: "food:test:grow", grams: 60),
            MealRecord(eatenDateTime: december(day: 5, hour: 12), foodID: "food:test:grow", grams: 200),
        ]
    }

    /// N = 3 の時は、お通じの日を含む 12/3〜12/5 の 3 日。食物繊維は (5 + 3 + 10) / 3 = 6 g、集めた菌は 20 + 12 + 40 = 72 匹。12/2 は入らない。
    @Test func lookbackCoversThreeDaysIncludingTheStoolDay() {
        expectClose(actual: lookbackAverageFiberGrams(meals: lookbackMeals, stoolDay: december(day: 5, hour: 21), lookbackDays: 3, master: master, calendar: calendar), expected: 6)
        #expect(lookbackCollectedBacteriaTotal(meals: lookbackMeals, stools: [], stoolDay: december(day: 5, hour: 21), lookbackDays: 3, master: master, tuning: makeTuning(), calendar: calendar) == 72)
    }

    /// N を変えると期間が変わる。N = 2 なら 12/4〜12/5 で、食物繊維は (3 + 10) / 2 = 6.5 g、集めた菌は 12 + 40 = 52 匹。
    @Test func changingLookbackDaysChangesTheSummary() {
        expectClose(actual: lookbackAverageFiberGrams(meals: lookbackMeals, stoolDay: december(day: 5), lookbackDays: 2, master: master, calendar: calendar), expected: 6.5)
        #expect(lookbackCollectedBacteriaTotal(meals: lookbackMeals, stools: [], stoolDay: december(day: 5), lookbackDays: 2, master: master, tuning: makeTuning(), calendar: calendar) == 52)
    }

    /// まとめの集めた菌は、日ごとの列の数の和と一致する。お通じの日のお通じより前に集めた菌は、その日の列と同じく旅立ちを引いて数える。
    /// 12/5 の 21 時のお通じで、12/5 の 40 匹は 28 匹になる → 20 + 12 + 28 = 60 匹。
    @Test func lookbackBacteriaEqualsTheSumOfTheDayColumns() {
        let stools = [StoolRecord(passedDateTime: december(day: 5, hour: 21), form: .banana)]
        let total = lookbackCollectedBacteriaTotal(meals: lookbackMeals, stools: stools, stoolDay: december(day: 5), lookbackDays: 3, master: master, tuning: makeTuning(), calendar: calendar)
        #expect(total == 60)
        #expect(total == (3...5).reduce(0) { $0 + Int(collectedBacteriaTotal(meals: lookbackMeals, stools: stools, interval: dayInterval(date: december(day: $1), calendar: calendar), master: master, tuning: makeTuning()).rounded()) })
    }

    /// 日ごとの数に端数がある時も、まとめは列に出す整数 (日ごとに四捨五入した数) の和にする。
    /// 12/3〜12/5 に毎日補菌の食材 50 g (3.5 匹) → 列は 4・4・4 匹で、まとめは 12 匹 (端数のまま足して丸めた 11 匹ではない)。
    @Test func lookbackBacteriaSumsTheRoundedDayColumns() {
        #expect(
            lookbackCollectedBacteriaTotal(
                meals: (3...5).map { MealRecord(eatenDateTime: december(day: $0, hour: 12), foodID: "food:test:add", grams: 50) },
                stools: [],
                stoolDay: december(day: 5),
                lookbackDays: 3,
                master: master,
                tuning: makeTuning(),
                calendar: calendar
            ) == 12)
    }

    /// N が 0 の時は、まとめの数はどちらも 0。
    @Test func zeroLookbackDaysGivesZero() {
        expectClose(actual: lookbackAverageFiberGrams(meals: lookbackMeals, stoolDay: december(day: 5), lookbackDays: 0, master: master, calendar: calendar), expected: 0)
        #expect(lookbackCollectedBacteriaTotal(meals: lookbackMeals, stools: [], stoolDay: december(day: 5), lookbackDays: 0, master: master, tuning: makeTuning(), calendar: calendar) == 0)
    }

    /// 同じ日に実感が 2 件ある時 (記録の画面が 1 日 1 件にするため通常は起きない) は、並びの最後のものを返す。
    @Test func duplicatedFeelingOfTheDayReturnsTheLastOne() {
        #expect(
            feelingOfDay(
                feelings: [
                    FeelingRecord(feltDate: feltDate(dateTime: december(day: 5), timeZone: calendar.timeZone), bellyLightness: 1, skinCondition: 1, mood: 1),
                    FeelingRecord(feltDate: feltDate(dateTime: december(day: 5), timeZone: calendar.timeZone), bellyLightness: 4, skinCondition: 4, mood: 4),
                ],
                day: december(day: 5),
                calendar: calendar
            )?.mood == 4)
    }

    // MARK: - お通じの日の並びと表の背景・行の高さ

    /// 11/29〜12/5 の 7 日に、12/1 に 1 回、12/4 に 2 回のお通じ。7 日の外の 11/28 にも 1 回。
    var stoolsAroundWeek: [StoolRecord] {
        [
            StoolRecord(passedDateTime: december(day: 1, hour: 7), form: .hard),
            StoolRecord(passedDateTime: december(day: 4, hour: 7), form: .banana),
            StoolRecord(passedDateTime: december(day: 4, hour: 21), form: .soft),
            StoolRecord(passedDateTime: december(day: -2, hour: 7), form: .banana),
        ]
    }

    /// 11/29〜12/5 の 7 日。
    var week: [Date] { daysInInterval(interval: oneWeekInterval(now: december(day: 5), calendar: calendar), calendar: calendar) }

    /// お通じのあった日の添字だけを新しい順に返す。1 日に 2 回あっても 1 日として数え、7 日の外のお通じは入らない。
    /// 12/4 は 7 日の 6 番目 (添字 5)、12/1 は 3 番目 (添字 2)。
    @Test func stoolDayIndicesAreNewestFirstAndOncePerDay() {
        #expect(stoolDayIndicesNewestFirst(days: week, stools: stoolsAroundWeek, calendar: calendar) == [5, 2])
    }

    /// お通じの無い週は空 (画面はまとめの代わりに説明を出す)。
    @Test func weekWithoutStoolHasNoStoolDays() {
        #expect(stoolDayIndicesNewestFirst(days: week, stools: [], calendar: calendar).isEmpty)
    }

    /// 背景を敷くのは、最後のお通じの日 (12/4) までの N 日。最初のお通じの日 (12/1) の N 日ではない。
    @Test func highlightedDaysAreTheLookbackOfTheLatestStoolDay() {
        #expect(lookbackHighlightedDays(days: week, stools: stoolsAroundWeek, lookbackDays: 3, calendar: calendar) == [december(day: 2), december(day: 3), december(day: 4)])
        #expect(lookbackHighlightedDays(days: week, stools: stoolsAroundWeek, lookbackDays: 1, calendar: calendar) == [december(day: 4)])
    }

    /// お通じの無い週は背景を敷かない。
    @Test func noHighlightWithoutStool() {
        #expect(lookbackHighlightedDays(days: week, stools: [], lookbackDays: 3, calendar: calendar).isEmpty)
    }

    /// お通じの行の高さに使う回数は、1 日の回数の最大 (12/4 の 2 回)。お通じの無い週と日が無い時は 0。
    @Test func maxStoolCountOfDayIsTheBusiestDay() {
        #expect(maxStoolCountOfDay(days: week, stools: stoolsAroundWeek, calendar: calendar) == 2)
        #expect(maxStoolCountOfDay(days: week, stools: [], calendar: calendar) == 0)
        #expect(maxStoolCountOfDay(days: [], stools: stoolsAroundWeek, calendar: calendar) == 0)
    }

    /// 期間の始まりの時刻は入り、終わりの時刻 (翌日の 0 時) は入らない。
    @Test func dayIntervalIncludesStartAndExcludesEnd() {
        #expect(isInDayInterval(date: december(day: 5), interval: december5))
        #expect(isInDayInterval(date: december(day: 5, hour: 23, minute: 59, second: 59), interval: december5))
        #expect(!isInDayInterval(date: december(day: 6), interval: december5))
        #expect(!isInDayInterval(date: december(day: 4, hour: 23, minute: 59, second: 59), interval: december5))
    }
}
