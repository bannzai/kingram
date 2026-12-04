import Combine
import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import Kingram

/// 菌の画面に出す数 (期間・菌ごとの数の一覧・旅立った数・描く菌) と、腸の形・菌の揺れのテスト。
struct BacteriaScreenCountsTests {
    /// 同梱のデータ。見本のごぼう 100 g が 4 つの菌に 5.7 匹ずつ届く (`CollectedBacteriaTests.burdockWithBundledMaster`)
    let master: Master
    /// 計算に効く値を、`documents/DIRECTION.md` の「調整値」の仮の既定値にした調整値。同梱の Tuning.json を後で調整してもテストの期待値が変わらないよう、ここに書く
    let tuning = Tuning(
        bacteriaPerFiberGram: 4,
        bacteriaPerTenGramsOfAddFood: 0.7,
        stoolDepartureRatio: 0.3,
        lookbackDaysBeforeStool: 3,
        drawnBacteriaLimit: 200,
        bacteriumScale: 1,
        wiggleSecondsLowerBound: 2.5,
        wiggleSecondsUpperBound: 6.5,
        gutPostsPerOpen: 12
    )
    /// 日の区切りを UTC にした暦 (テストを動かす端末の時間帯によらないため)
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-12-05 15:30 (UTC)
    let now = Date(timeIntervalSince1970: 1_796_484_600)
    /// `now` の日の 0 時 (2026-12-05 00:00 UTC)
    let startOfToday = Date(timeIntervalSince1970: 1_796_428_800)

    /// 同梱のデータを読む
    init() throws {
        master = try loadBundledJSON(type: Master.self, resource: "Master")
    }

    /// 今日の 0 時から `hours` 時間後の時刻を返す。
    func today(hours: Double) -> Date { startOfToday.addingTimeInterval(hours * 60 * 60) }

    // MARK: - 期間

    /// 今日は、今日の 0 時から明日の 0 時まで。
    @Test func todayIsFromStartOfTodayToStartOfTomorrow() {
        #expect(BacteriaPeriod.today.interval(now: now, calendar: calendar) == DateInterval(start: startOfToday, duration: 24 * 60 * 60))
    }

    /// 1 週間は、6 日前の 0 時から明日の 0 時までの 7 日。
    @Test func weekIsTheSevenDaysEndingToday() {
        #expect(
            BacteriaPeriod.week.interval(now: now, calendar: calendar)
                == DateInterval(start: startOfToday.addingTimeInterval(-6 * 24 * 60 * 60), duration: 7 * 24 * 60 * 60))
    }

    /// 0 時ちょうどは、その日の今日に入る (前の日にならない)。
    @Test func midnightBelongsToThatDay() {
        #expect(BacteriaPeriod.today.interval(now: startOfToday, calendar: calendar).start == startOfToday)
    }

    // MARK: - 菌ごとの数の一覧

    /// 一覧は、計算の関数 `collectedBacteria(meals:stools:interval:master:tuning:)` の結果を菌ごとに四捨五入した数と一致し、
    /// 同梱のデータの菌の順に並び、0 匹になる菌は出ない。見本の記録の 1 週間で確かめる。
    @MainActor
    @Test func rowsMatchCollectedBacteriaForSampleRecords() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try insertSampleRecords(context: container.mainContext, now: now, calendar: calendar)
        let meals = try container.mainContext.fetch(FetchDescriptor<MealRecord>())
        let stools = try container.mainContext.fetch(FetchDescriptor<StoolRecord>())
        for period in BacteriaPeriod.allCases {
            let collected = collectedBacteria(
                meals: meals, stools: stools, interval: period.interval(now: now, calendar: calendar), master: master, tuning: tuning)
            let rows = bacteriumCountRows(collected: collected, master: master)
            #expect(!rows.isEmpty, "\(period) の見本の記録で一覧が空")
            #expect(
                rows.map(\.bacterium.id)
                    == master.bacteria.map(\.id).filter { Int((collected[$0] ?? 0).rounded()) > 0 },
                "\(period) の一覧の菌と並びが計算の結果と違う")
            for row in rows {
                #expect(row.count == Int((collected[row.bacterium.id] ?? .nan).rounded()), "\(period) の \(row.bacterium.id)")
            }
        }
    }

    /// 見本のごぼう 100 g だけの今日は、4 つの菌が 5.7 匹 → 6 匹ずつ並ぶ。
    @Test func burdockRowsAreRoundedPerBacterium() {
        #expect(
            bacteriumCountRows(
                collected: collectedBacteria(
                    meals: [MealRecord(eatenDateTime: today(hours: 7), foodID: "food:mext-8-2023:06084", grams: 100)],
                    stools: [], interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning),
                master: master
            ).map { "\($0.bacterium.id)=\($0.count)" } == [
                "bacterium:genus:bifidobacterium=6",
                "bacterium:genus:lactobacillus=6",
                "bacterium:genus:ruminococcus=6",
                "bacterium:genus:blautia=6",
            ])
    }

    /// 四捨五入で 0 匹になる菌 (0.49) は出さず、1 匹になる菌 (0.5) は出す。同梱のデータに無い菌は出さない。
    @Test func rowsOmitZeroAndUnknownBacteria() {
        #expect(
            bacteriumCountRows(
                collected: ["bacterium:genus:bifidobacterium": 0.49, "bacterium:genus:lactobacillus": 0.5, "bacterium:test:removed": 30],
                master: master
            ).map { "\($0.bacterium.id)=\($0.count)" } == ["bacterium:genus:lactobacillus=1"])
    }

    /// 記録が無い時は一覧が空。
    @Test func noRecordsMakeNoRows() {
        #expect(bacteriumCountRows(collected: [:], master: master).isEmpty)
    }

    // MARK: - 旅立った数

    /// ごぼう 100 g (22.8 匹) の後のお通じで、30% の 6.84 匹 → 7 匹が旅立つ。
    @Test func stoolAfterMealDepartsRatio() {
        #expect(
            departedBacteriaCount(
                meals: [MealRecord(eatenDateTime: today(hours: 7), foodID: "food:mext-8-2023:06084", grams: 100)],
                stools: [StoolRecord(passedDateTime: today(hours: 8), form: .banana)],
                interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning) == 7)
    }

    /// 2 回のお通じは、1 回目の残り (15.96 匹) からまた 30% が旅立ち、合計 6.84 + 4.788 = 11.628 → 12 匹。
    @Test func twoStoolsDepartFromWhatRemains() {
        #expect(
            departedBacteriaCount(
                meals: [MealRecord(eatenDateTime: today(hours: 7), foodID: "food:mext-8-2023:06084", grams: 100)],
                stools: [StoolRecord(passedDateTime: today(hours: 8), form: .banana), StoolRecord(passedDateTime: today(hours: 20), form: .soft)],
                interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning) == 12)
    }

    /// 食べたものより前のお通じでは、まだ集めていないので 0 匹。
    @Test func stoolBeforeMealDepartsNothing() {
        #expect(
            departedBacteriaCount(
                meals: [MealRecord(eatenDateTime: today(hours: 9), foodID: "food:mext-8-2023:06084", grams: 100)],
                stools: [StoolRecord(passedDateTime: today(hours: 8), form: .banana)],
                interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning) == 0)
    }

    /// お通じが無ければ 0 匹。期間の外 (昨日) のお通じも数えない。
    @Test func noStoolInIntervalDepartsNothing() {
        let meals = [MealRecord(eatenDateTime: today(hours: 7), foodID: "food:mext-8-2023:06084", grams: 100)]
        let interval = BacteriaPeriod.today.interval(now: now, calendar: calendar)
        #expect(departedBacteriaCount(meals: meals, stools: [], interval: interval, master: master, tuning: tuning) == 0)
        #expect(
            departedBacteriaCount(
                meals: meals, stools: [StoolRecord(passedDateTime: today(hours: -1), form: .banana)], interval: interval, master: master, tuning: tuning) == 0)
    }

    /// 日付が変わった通知を受けると、その時の時刻を流し、それを渡すと期間が新しい日の今日になる。ほかの通知では流さない。
    @MainActor
    @Test func dayChangedNotificationRefreshesTodayInterval() throws {
        let notificationCenter = NotificationCenter()
        let nextDay = startOfToday.addingTimeInterval(24 * 60 * 60 + 60)
        var received: [Date] = []
        let cancellable = bacteriaDayChangedPublisher(notificationCenter: notificationCenter, currentDate: { nextDay }).sink { received.append($0) }
        defer { cancellable.cancel() }
        notificationCenter.post(name: .NSSystemClockDidChange, object: nil)
        notificationCenter.post(name: .NSCalendarDayChanged, object: nil)
        // メインの RunLoop に流れ込むまで待つ。条件が成り立つまでの待ちで、1 秒は CI の runner での余裕
        let deadline = Date.now.addingTimeInterval(1)
        while received.isEmpty && Date.now < deadline {
            RunLoop.main.run(until: Date.now.addingTimeInterval(0.01))
        }
        #expect(received == [nextDay])
        #expect(
            BacteriaPeriod.today.interval(now: try #require(received.first), calendar: calendar).start
                == startOfToday.addingTimeInterval(24 * 60 * 60))
    }

    // MARK: - 期間のお通じ

    /// 「旅立った」の行を出すかは、期間の始まり (0 時ちょうど) を含み、終わり (明日の 0 時ちょうど) を含まない。
    @Test func hasStoolIncludesStartAndExcludesEnd() {
        let interval = BacteriaPeriod.today.interval(now: now, calendar: calendar)
        #expect(hasStool(stools: [StoolRecord(passedDateTime: startOfToday, form: .banana)], interval: interval))
        #expect(hasStool(stools: [StoolRecord(passedDateTime: today(hours: 23.99), form: .banana)], interval: interval))
        #expect(!hasStool(stools: [StoolRecord(passedDateTime: today(hours: 24), form: .banana)], interval: interval))
        #expect(!hasStool(stools: [StoolRecord(passedDateTime: today(hours: -0.01), form: .banana)], interval: interval))
        #expect(!hasStool(stools: [], interval: interval))
    }

    /// 記録を促す 1 行を出すかは、期間の中の食べたものの有無で決め、始まりを含み終わりを含まない。印の無い食材 (菌が 0 匹) でも記録があれば促さない。
    @Test func hasMealIncludesStartAndExcludesEnd() {
        let interval = BacteriaPeriod.today.interval(now: now, calendar: calendar)
        #expect(hasMeal(meals: [MealRecord(eatenDateTime: startOfToday, foodID: "food:mext-8-2023:06084", grams: 100)], interval: interval))
        #expect(!hasMeal(meals: [MealRecord(eatenDateTime: today(hours: 24), foodID: "food:mext-8-2023:06084", grams: 100)], interval: interval))
        #expect(!hasMeal(meals: [MealRecord(eatenDateTime: today(hours: -0.01), foodID: "food:mext-8-2023:06084", grams: 100)], interval: interval))
        #expect(!hasMeal(meals: [], interval: interval))
        #expect(hasMeal(meals: [MealRecord(eatenDateTime: today(hours: 9), foodID: "food:test:not-in-master", grams: 100)], interval: interval))
    }

    /// 昨日だけお通じがある時は、今日には無く、1 週間にはある。
    @Test func stoolOnlyYesterdayCountsForWeekNotToday() {
        let stools = [StoolRecord(passedDateTime: today(hours: -16), form: .banana)]
        #expect(!hasStool(stools: stools, interval: BacteriaPeriod.today.interval(now: now, calendar: calendar)))
        #expect(hasStool(stools: stools, interval: BacteriaPeriod.week.interval(now: now, calendar: calendar)))
    }

    /// 1 週間の始まり (6 日前の 0 時ちょうど) のお通じは 1 週間に入り、その直前 (7 日前の 23:59 台) は入らない。
    @Test func weekStartIsIncludedAndJustBeforeIsExcluded() {
        let interval = BacteriaPeriod.week.interval(now: now, calendar: calendar)
        let sixDaysAgoStart = startOfToday.addingTimeInterval(-6 * 24 * 60 * 60)
        #expect(hasStool(stools: [StoolRecord(passedDateTime: sixDaysAgoStart, form: .banana)], interval: interval))
        #expect(!hasStool(stools: [StoolRecord(passedDateTime: sixDaysAgoStart.addingTimeInterval(-60), form: .banana)], interval: interval))
    }

    /// 1 週間の始まりちょうどに食べたものは 1 週間の数に入り、その 1 分前に食べたものは入らない。
    @Test func mealAtWeekStartCountsAndJustBeforeDoesNot() {
        let interval = BacteriaPeriod.week.interval(now: now, calendar: calendar)
        let sixDaysAgoStart = startOfToday.addingTimeInterval(-6 * 24 * 60 * 60)
        /// `eatenDateTime` にごぼう 100 g を食べた時の、1 週間の一覧の合計を返す。
        func weekTotal(eatenDateTime: Date) -> Int {
            bacteriumCountRows(
                collected: collectedBacteria(
                    meals: [MealRecord(eatenDateTime: eatenDateTime, foodID: "food:mext-8-2023:06084", grams: 100)], stools: [], interval: interval,
                    master: master, tuning: tuning),
                master: master
            ).map(\.count).reduce(0, +)
        }
        #expect(weekTotal(eatenDateTime: sixDaysAgoStart) == 24)
        #expect(weekTotal(eatenDateTime: sixDaysAgoStart.addingTimeInterval(-60)) == 0)
    }

    // MARK: - 菌の色

    /// "#RRGGBB" は 16 進の値の色になる。`#` が無い時と 16 進として読めない時は補足の文字の色になる。
    @Test func bacteriumColorReadsHexAndFallsBack() {
        #expect(bacteriumColor(colorHex: "#E7A99C") == Color(hex: 0xE7A99C))
        #expect(bacteriumColor(colorHex: "E7A99C") == Palette.sub)
        #expect(bacteriumColor(colorHex: "#ZZZZZZ") == Palette.sub)
        #expect(bacteriumColor(colorHex: "") == Palette.sub)
    }

    // MARK: - 描く菌

    /// 合計が上限を超える時は、同じ割合で減らす。150 + 100 = 250 匹を上限 200 にすると 120 + 80。
    @Test func drawnBacteriaAreScaledDownToLimit() throws {
        let bifidobacterium = try #require(master.bacteria.first { $0.id == "bacterium:genus:bifidobacterium" })
        let lactobacillus = try #require(master.bacteria.first { $0.id == "bacterium:genus:lactobacillus" })
        let drawn = drawnBacteria(rows: [(bifidobacterium, 150), (lactobacillus, 100)], limit: 200)
        #expect(drawn.filter { $0.id == bifidobacterium.id }.count == 120)
        #expect(drawn.filter { $0.id == lactobacillus.id }.count == 80)
    }

    /// 合計がちょうど上限の時と上限より少ない時は、減らさない。上限 + 1 の時は上限まで減らす。上限 0 の時は 1 匹も描かない。
    @Test func drawnBacteriaKeepCountsWithinLimit() throws {
        let bifidobacterium = try #require(master.bacteria.first { $0.id == "bacterium:genus:bifidobacterium" })
        #expect(drawnBacteria(rows: [(bifidobacterium, 200)], limit: 200).count == 200)
        // 上限 + 1 の時は減らして上限ちょうどにする
        #expect(drawnBacteria(rows: [(bifidobacterium, 201)], limit: 200).count == 200)
        #expect(drawnBacteria(rows: [(bifidobacterium, 30)], limit: 200).count == 30)
        #expect(drawnBacteria(rows: [(bifidobacterium, 30)], limit: 0).isEmpty)
    }

    // MARK: - 腸の形と揺れ

    /// 腸の入口と出口は、見本の `GUT_D` の始点 (54, 44) と終点 (232, 332)。範囲の外は端に収める。
    @Test func gutPointEndsMatchMock() {
        #expect(gutPoint(fraction: 0) == CGPoint(x: 54, y: 44))
        #expect(gutPoint(fraction: -1) == CGPoint(x: 54, y: 44))
        #expect(abs(gutPoint(fraction: 1).x - 232) < 0.000001 && abs(gutPoint(fraction: 1).y - 332) < 0.000001)
        #expect(abs(gutPoint(fraction: 2).x - 232) < 0.000001 && abs(gutPoint(fraction: 2).y - 332) < 0.000001)
    }

    /// 最初の折り返しの真ん中は、右へ張り出した (258, 80)。全長は 直線 802 + 半円 4 つ (36π × 4)。
    @Test func firstBendMiddleBulgesRight() {
        let point = gutPoint(fraction: (168 + 18 * .pi) / (802 + 144 * .pi))
        #expect(abs(point.x - 258) < 0.000001 && abs(point.y - 80) < 0.000001)
    }

    /// 2 つ目の折り返しの真ん中は、左へ張り出した (30, 152)。
    @Test func secondBendMiddleBulgesLeft() {
        let point = gutPoint(fraction: (168 + 36 * .pi + 156 + 18 * .pi) / (802 + 144 * .pi))
        #expect(abs(point.x - 30) < 0.000001 && abs(point.y - 152) < 0.000001)
    }

    /// 視差効果を減らす設定の時は、時刻によらず同じ位置と向きで止まる。
    @Test func reduceMotionStopsWiggle() {
        let first = bacteriumWiggle(time: 0, roundTripSeconds: 4, phase: 0.3, reduceMotion: true)
        let later = bacteriumWiggle(time: 1.3, roundTripSeconds: 4, phase: 0.3, reduceMotion: true)
        #expect(first.offset == later.offset && first.degrees == later.degrees)
    }

    /// 往復の秒数が 0 以下の時は、視差効果を減らす設定が無くても、時刻によらず往復の真ん中 (0.5、位置 (0.5, -1)・1°) で止まる (0 で割らない)。
    @Test func nonPositiveRoundTripStopsWiggle() {
        for roundTripSeconds in [0.0, -1.0] {
            for time in [0.0, 1.3] {
                let wiggle = bacteriumWiggle(time: time, roundTripSeconds: roundTripSeconds, phase: 0.3, reduceMotion: false)
                #expect(wiggle.offset == CGSize(width: 0.5, height: -1) && wiggle.degrees == 1, "秒数 \(roundTripSeconds)・時刻 \(time)")
            }
        }
    }

    /// 設定が無い時は、往復の始まりが見本の (-3, 2)・-14°、半分の時刻で (4, -4)・16° になり、1 往復で始まりに戻る。
    @Test func wiggleMovesBetweenMockEnds() {
        let start = bacteriumWiggle(time: 0, roundTripSeconds: 4, phase: 0, reduceMotion: false)
        let half = bacteriumWiggle(time: 2, roundTripSeconds: 4, phase: 0, reduceMotion: false)
        let round = bacteriumWiggle(time: 4, roundTripSeconds: 4, phase: 0, reduceMotion: false)
        #expect(abs(start.offset.width + 3) < 0.000001 && abs(start.offset.height - 2) < 0.000001 && abs(start.degrees + 14) < 0.000001)
        #expect(abs(half.offset.width - 4) < 0.000001 && abs(half.offset.height + 4) < 0.000001 && abs(half.degrees - 16) < 0.000001)
        #expect(abs(round.offset.width - start.offset.width) < 0.000001 && abs(round.degrees - start.degrees) < 0.000001)
    }

    /// 見本の `rng(7)` (mulberry32) と同じ値を同じ順で返す。期待値は見本の関数を node で実行して得た最初の 3 つ。
    @Test func gutRandomMatchesMockRng() {
        var random = GutRandom(state: 7)
        #expect(random.next() == 0.011704753153026104)
        #expect(random.next() == 0.061958257574588060)
        #expect(random.next() == 0.97690763277933002)
    }

    /// 同じ種の乱数は毎回同じ並びで、0 以上 1 未満に収まる。
    @Test func gutRandomIsRepeatableAndInRange() {
        var first = GutRandom(state: 7)
        var second = GutRandom(state: 7)
        for _ in 0..<1000 {
            let value = first.next()
            #expect(value == second.next())
            #expect(value >= 0 && value < 1)
        }
    }

    // MARK: - 見本の記録

    /// 見本の記録は、2 回入れても 1 組 (食べたもの 9 件・お通じ 2 件) のまま。
    @MainActor
    @Test func sampleRecordsAreInsertedOnce() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try insertSampleRecords(context: container.mainContext, now: now, calendar: calendar)
        try insertSampleRecords(context: container.mainContext, now: now, calendar: calendar)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<MealRecord>()) == 9)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<StoolRecord>()) == 2)
    }

    /// 前の日に入れた見本の記録は、次の日に入れ直すと 1 組のまま次の日を最後の日とする 7 日に置き直され、次の日の今日に入る。
    @MainActor
    @Test func sampleRecordsMoveToTheNewDayWhenInsertedAgain() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try insertSampleRecords(context: container.mainContext, now: now, calendar: calendar)
        let nextDay = now.addingTimeInterval(24 * 60 * 60)
        try insertSampleRecords(context: container.mainContext, now: nextDay, calendar: calendar)
        let meals = try container.mainContext.fetch(FetchDescriptor<MealRecord>())
        let stools = try container.mainContext.fetch(FetchDescriptor<StoolRecord>())
        #expect(meals.count == 9 && stools.count == 2)
        let nextDayInterval = BacteriaPeriod.today.interval(now: nextDay, calendar: calendar)
        #expect(hasMeal(meals: meals, interval: nextDayInterval))
        #expect(hasStool(stools: stools, interval: nextDayInterval))
    }

    /// 見本の記録の今日の分では、お通じで菌が旅立ち、1 週間の合計は今日より多い (菌の画面の切り替えと「旅立った」の行が見える形)。
    @MainActor
    @Test func sampleRecordsShowDepartureTodayAndMoreInWeek() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        try insertSampleRecords(context: container.mainContext, now: now, calendar: calendar)
        let meals = try container.mainContext.fetch(FetchDescriptor<MealRecord>())
        let stools = try container.mainContext.fetch(FetchDescriptor<StoolRecord>())
        /// 期間の一覧の合計 (匹) を返す。
        func total(period: BacteriaPeriod) -> Int {
            bacteriumCountRows(
                collected: collectedBacteria(
                    meals: meals, stools: stools, interval: period.interval(now: now, calendar: calendar), master: master, tuning: tuning),
                master: master
            ).map(\.count).reduce(0, +)
        }
        #expect(
            departedBacteriaCount(
                meals: meals, stools: stools, interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning) > 0)
        #expect(total(period: .week) > total(period: .today))
    }
}
