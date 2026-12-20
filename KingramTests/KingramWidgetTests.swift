import Foundation
import SwiftData
import Testing
import WidgetKit

@testable import Kingram

/// Widget に描く中身 (菌の数・描く菌・置き方・出す文・タイムライン) と、記録を変えた時の描き直しの依頼のテスト。
struct KingramWidgetTests {
    /// 同梱のデータ。見本のごぼう 100 g が 7 つの菌に 22.8 / 7 匹ずつ届く (`CollectedBacteriaTests.burdockWithBundledMaster`)
    let master: Master
    /// 計算に効く値を、`documents/DIRECTION.md` の「調整値」の既定値にした調整値。同梱の Tuning.json を後で調整してもテストの期待値が変わらないよう、ここに書く
    let tuning = Tuning(
        bacteriaPerFiberGram: 4,
        bacteriaPerTenGramsOfAddFood: 0.7,
        bacteriaPerTenGramsOfGrowFoodWithoutFiber: 0.7,
        bacteriaPerBacteriumOfMealWithoutGrams: 1,
        stoolDepartureRatio: 0.3,
        lookbackDaysBeforeStool: 3,
        drawnBacteriaLimit: 200,
        bacteriumScale: 1,
        wiggleSecondsLowerBound: 2.5,
        wiggleSecondsUpperBound: 6.5,
        gutPostsPerOpen: 12,
        widgetDrawnBacteriaLimit: 60,
        widgetBacteriumScale: 2,
        connectionDimmedNodeOpacity: 0.35,
        stoolRainEmojiCount: 100,
        stoolRainSeconds: 3.0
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

    /// 今日の 0 時から `hours` 時間後の時刻を返す (負の数で昨日以前)。
    func today(hours: Double) -> Date { startOfToday.addingTimeInterval(hours * 60 * 60) }

    /// 昨日のヨーグルトと納豆、今日のごぼうと、今日のうんち 1 回の記録
    var mealsOfYesterdayAndToday: [MealRecord] {
        [
            MealRecord(eatenDateTime: today(hours: -12), foodID: "food:mext-8-2023:13025", grams: 100),
            MealRecord(eatenDateTime: today(hours: -10), foodID: "food:mext-8-2023:04046", grams: 45),
            MealRecord(eatenDateTime: today(hours: 7), foodID: "food:mext-8-2023:06084", grams: 100),
        ]
    }

    // MARK: - 数

    /// Widget の菌ごとの数は、菌の画面の「今日」の一覧と同じ値になる (昨日の記録は数えず、今日のうんちの旅立ちは数える)。
    @Test func entryRowsMatchBacteriaScreenToday() {
        let stools = [StoolRecord(passedDateTime: today(hours: 12), form: .banana)]
        // 菌の画面 (`BacteriaScreen.body`) が今日の期間で求める一覧
        let screenRows = bacteriumCountRows(
            collected: collectedBacteria(
                meals: mealsOfYesterdayAndToday, stools: stools, interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master, tuning: tuning),
            master: master
        )
        #expect(!screenRows.isEmpty)
        #expect(
            kingramWidgetEntry(date: now, meals: mealsOfYesterdayAndToday, stools: stools, calendar: calendar, master: master, tuning: tuning).rows
                .map { "\($0.bacterium.id)=\($0.count)" } == screenRows.map { "\($0.bacterium.id)=\($0.count)" })
    }

    /// 今日のごぼう 100 g だけの日は、菌の画面と同じく 7 つの菌が 3 匹ずつで、腸には合計の 21 匹を描く。昨日の記録は混ざらない。
    @Test func burdockTodayDrawsTwentyOneBacteria() {
        let entry = kingramWidgetEntry(date: now, meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: tuning)
        #expect(
            entry.rows.map { "\($0.bacterium.id)=\($0.count)" } == [
                "bacterium:genus:bifidobacterium=3",
                "bacterium:genus:lactobacillus=3",
                "bacterium:genus:ruminococcus=3",
                "bacterium:genus:blautia=3",
                "bacterium:genus:bacteroides=3",
                "bacterium:genus:faecalibacterium=3",
                "bacterium:genus:anaerostipes=3",
            ])
        #expect(entry.drawnBacteria.count == 21)
        #expect(entry.hasMeal)
        #expect(entry.bacteriumScale == 2)
        #expect(kingramWidgetMessage(entry: entry) == nil)
    }

    /// 腸に描く菌は、調整値の「Widget の腸の中に描く菌の数の上限」までに減らす (菌の画面の上限とは別の値)。
    @Test func drawnBacteriaAreLimitedByWidgetTuning() {
        var limitedTuning = tuning
        limitedTuning.widgetDrawnBacteriaLimit = 10
        let entry = kingramWidgetEntry(date: now, meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: limitedTuning)
        #expect(entry.rows.map(\.count).reduce(0, +) == 21)
        #expect(entry.drawnBacteria.count <= 10)
        // 7 つの菌の 3 匹ずつに 10 / 21 を掛けて切り捨て、1 匹ずつ描く
        #expect(entry.drawnBacteria.count == 7)
    }

    // MARK: - 記録が無い時の文

    /// 今日食べたものの記録が無い時 (昨日の記録だけの時) は、菌のいない腸と、菌の画面と同じ記録をうながす文を出す。
    @Test func noMealTodayShowsEmptyGutAndPrompt() {
        let entry = kingramWidgetEntry(date: now, meals: Array(mealsOfYesterdayAndToday.prefix(2)), stools: [], calendar: calendar, master: master, tuning: tuning)
        #expect(entry.rows.isEmpty)
        #expect(entry.drawnBacteria.isEmpty)
        #expect(!entry.hasMeal)
        #expect(kingramWidgetMessage(entry: entry) == noMealMessage)
    }

    /// 今日食べたものの記録はあるが菌が 0 匹の時は、記録をうながす文ではなく、菌がまだいない旨を出す。
    @Test func mealWithoutBacteriaShowsNoBacteriaMessage() {
        let message = kingramWidgetMessage(entry: KingramWidgetEntry(date: now, rows: [], drawnBacteria: [], hasMeal: true, bacteriumScale: 2))
        #expect(message != nil)
        #expect(message != noMealMessage)
    }

    // MARK: - 置き方

    /// 同じ番号の菌は、何回求めても同じ点・向き・揺れに置く (描き直しても菌が飛び回らない)。
    @Test func placementIsSameForSameIndex() {
        for index in 0..<200 {
            #expect(gutBacteriumPlacement(index: index) == gutBacteriumPlacement(index: index))
        }
    }

    /// 置き方は、菌の画面が前から使っている乱数の引き方 (番号ごとの種から、線の上の点・横のずれ・縦のずれ・向き・往復の秒数・始める位置の順に引く) と同じ値になる (菌の画面の菌の位置を変えない)。
    @Test func placementKeepsBacteriaScreenRandomOrder() {
        for index in [0, 1, 199] {
            var random = GutRandom(state: UInt32(truncatingIfNeeded: index + 1) &* 2_654_435_761)
            let point = gutPoint(fraction: random.next())
            #expect(
                gutBacteriumPlacement(index: index)
                    == GutBacteriumPlacement(
                        center: CGPoint(x: point.x + (random.next() - 0.5) * 2 * gutBacteriumScatter, y: point.y + (random.next() - 0.5) * 2 * gutBacteriumScatter),
                        degrees: random.next() * 360,
                        wiggleSpeedFraction: random.next(),
                        wigglePhase: random.next()
                    ))
        }
    }

    /// 番号が違う菌は違う点に置き、どの菌も腸の見本の面の中に置く (散らばって見える)。
    @Test func placementsAreScatteredInsideGut() {
        let placements = (0..<200).map { gutBacteriumPlacement(index: $0) }
        #expect(Set(placements.map { "\($0.center.x),\($0.center.y)" }).count == 200)
        for placement in placements {
            #expect((0...gutCanvasSize.width).contains(placement.center.x))
            #expect((0...gutCanvasSize.height).contains(placement.center.y))
        }
    }

    /// 同じ記録からは、同じ菌が同じ並びで描かれる (並びの番号ごとの置き方は上のテストで同じ)。
    @Test func sameRecordsDrawSameBacteriaInSameOrder() {
        #expect(
            kingramWidgetEntry(date: now, meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: tuning).drawnBacteria.map(\.id)
                == kingramWidgetEntry(date: now.addingTimeInterval(60), meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: tuning)
                .drawnBacteria.map(\.id))
        #expect(!kingramWidgetEntry(date: now, meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: tuning).drawnBacteria.isEmpty)
    }

    // MARK: - 中の Widget の一覧

    /// 中の Widget の一覧は、数の多い順に 4 行まで。数が同じ菌は同梱のデータの順のまま。
    @Test func listedRowsAreTopFourByCount() {
        let bacteria = Array(master.bacteria.prefix(5))
        #expect(
            kingramWidgetListedRows(rows: zip(bacteria, [3, 9, 3, 1, 9]).map { (bacterium: $0, count: $1) }).map(\.bacterium.id) == [bacteria[1].id, bacteria[4].id, bacteria[0].id, bacteria[2].id])
    }

    /// 菌が 4 種類以下の日は、全部の種類を数の多い順に出す。菌がいない日は何も出さない。
    @Test func listedRowsWithFourOrFewerKinds() {
        let bacteria = Array(master.bacteria.prefix(4))
        #expect(kingramWidgetListedRows(rows: []).isEmpty)
        #expect(
            kingramWidgetListedRows(rows: zip(bacteria.prefix(2), [1, 5]).map { (bacterium: $0, count: $1) }).map(\.bacterium.id)
                == [bacteria[1].id, bacteria[0].id])
        #expect(
            kingramWidgetListedRows(rows: zip(bacteria, [2, 8, 4, 6]).map { (bacterium: $0, count: $1) }).map(\.bacterium.id)
                == [bacteria[1].id, bacteria[3].id, bacteria[2].id, bacteria[0].id])
    }

    // MARK: - タイムライン

    /// タイムラインは今と明日の 0 時の 2 つで、明日の 0 時の中身は 0 時を今として求める (今日の記録は昨日になり、空の腸になる)。明日の 0 時の後に読み直してもらう。
    @Test func timelineRedrawsAtStartOfTomorrow() {
        let startOfTomorrow = today(hours: 24)
        let timeline = kingramWidgetTimeline(now: now, meals: mealsOfYesterdayAndToday, stools: [], calendar: calendar, master: master, tuning: tuning)
        #expect(timeline.entries.map(\.date) == [now, startOfTomorrow])
        #expect(timeline.entries[0].drawnBacteria.count == 21)
        #expect(timeline.entries[1].drawnBacteria.isEmpty)
        #expect(!timeline.entries[1].hasMeal)
        #expect(timeline.policy == .after(startOfTomorrow))
    }

    // MARK: - 描き直しの依頼

    /// 食べたものを記録した時は、保存してから Widget に描き直しを頼む。
    @Test func insertingMealRequestsWidgetReload() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        var reloadCount = 0
        try insertRecord(
            record: MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100), context: container.mainContext,
            reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 1)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).count == 1)
        #expect(!container.mainContext.hasChanges)
    }

    /// 食べたものを消した時は、保存してから Widget に描き直しを頼む。
    @Test func deletingMealRequestsWidgetReload() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let meal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100)
        container.mainContext.insert(meal)
        try container.mainContext.save()
        var reloadCount = 0
        try deleteRecord(record: meal, context: container.mainContext, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 1)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).isEmpty)
        #expect(!container.mainContext.hasChanges)
    }

    /// 食べたものの量を直した時は、量を書き換えて保存してから Widget に描き直しを頼む。量を空にした時は量の無い記録に戻す。
    @Test func updatingMealGramsSavesAndRequestsWidgetReload() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let meal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: nil)
        container.mainContext.insert(meal)
        try container.mainContext.save()
        var reloadCount = 0
        try updateMealGrams(meal: meal, grams: 162, context: container.mainContext, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 1)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map(\.grams) == [162])
        #expect(!container.mainContext.hasChanges)
        try updateMealGrams(meal: meal, grams: nil, context: container.mainContext, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 2)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).map(\.grams) == [nil])
    }

    /// 保存で投げる失敗
    struct SaveFailure: Error, Equatable {}

    /// 保存に失敗した時は投げ、描き直しを頼まない (記録を足した時)。
    @Test func failedInsertDoesNotRequestWidgetReload() throws {
        // 入れ物はテストの終わりまで持つ。文脈だけを残して入れ物を解放すると、文脈を使った時にプロセスごと止まるため
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        var reloadCount = 0
        #expect(throws: SaveFailure()) {
            try insertRecord(
                record: MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100), context: container.mainContext,
                save: { _ in throw SaveFailure() }, reloadWidgets: { reloadCount += 1 })
        }
        #expect(reloadCount == 0)
    }

    /// 保存に失敗した時は投げ、描き直しを頼まない (記録を消した時)。
    @Test func failedDeleteDoesNotRequestWidgetReload() throws {
        // 入れ物はテストの終わりまで持つ (上のテストと同じ理由)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let meal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100)
        container.mainContext.insert(meal)
        try container.mainContext.save()
        var reloadCount = 0
        #expect(throws: SaveFailure()) {
            try deleteRecord(record: meal, context: container.mainContext, save: { _ in throw SaveFailure() }, reloadWidgets: { reloadCount += 1 })
        }
        #expect(reloadCount == 0)
    }

    /// 保存に失敗した時は投げ、描き直しを頼まない (食べたものの量を直した時)。
    @Test func failedMealGramsUpdateDoesNotRequestWidgetReload() throws {
        // 入れ物はテストの終わりまで持つ (上のテストと同じ理由)
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let meal = MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: nil)
        container.mainContext.insert(meal)
        try container.mainContext.save()
        var reloadCount = 0
        #expect(throws: SaveFailure()) {
            try updateMealGrams(meal: meal, grams: 100, context: container.mainContext, save: { _ in throw SaveFailure() }, reloadWidgets: { reloadCount += 1 })
        }
        #expect(reloadCount == 0)
    }

    /// 食べたものの保存に失敗して文脈に残った変更は、その後の実感の保存で一緒に書かれる。その時も描き直しを頼む。
    @Test func feelingSaveAfterFailedMealSaveRequestsWidgetReload() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        var reloadCount = 0
        #expect(throws: SaveFailure()) {
            try insertRecord(
                record: MealRecord(eatenDateTime: now, foodID: "food:mext-8-2023:06084", grams: 100), context: container.mainContext,
                save: { _ in throw SaveFailure() }, reloadWidgets: { reloadCount += 1 })
        }
        #expect(reloadCount == 0)
        try saveFeeling(feltDate: startOfToday, bellyLightness: 3, skinCondition: 3, mood: 3, context: container.mainContext, reloadWidgets: { reloadCount += 1 })
        #expect(reloadCount == 1)
        #expect(try container.mainContext.fetch(FetchDescriptor<MealRecord>()).count == 1)
        #expect(!container.mainContext.hasChanges)
    }

    // MARK: - Widget が記録を読む

    /// Widget は記録の入れ物から食べたものとうんちを読み、菌の画面の今日と同じ数で描く。
    @Test func loadTimelineReadsRecordsFromContainer() throws {
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        for meal in mealsOfYesterdayAndToday {
            container.mainContext.insert(meal)
        }
        try container.mainContext.save()
        let timeline = loadKingramWidgetTimeline(
            now: now, makeContainer: { container }, loadTuningValue: { tuning }, calendar: calendar, master: master)
        #expect(timeline.entries.map(\.date) == [now, today(hours: 24)])
        #expect(timeline.entries[0].drawnBacteria.count == 21)
        #expect(timeline.policy == .after(today(hours: 24)))
    }

    /// 記録の入れ物を、呼び出し側が持たずに渡した時 (Widget が端末の保存データを開く時と同じ) も、入れ物を解放せずに記録を読める。
    @Test func loadTimelineKeepsContainerWhileReading() throws {
        let url = URL.temporaryDirectory.appending(path: "KingramWidgetTests-\(UUID().uuidString).store")
        do {
            let writer = try ModelContainer(for: Schema(recordModelTypes), configurations: ModelConfiguration(schema: Schema(recordModelTypes), url: url))
            for meal in mealsOfYesterdayAndToday {
                writer.mainContext.insert(meal)
            }
            try writer.mainContext.save()
        }
        #expect(
            loadKingramWidgetTimeline(
                now: now,
                makeContainer: { try ModelContainer(for: Schema(recordModelTypes), configurations: ModelConfiguration(schema: Schema(recordModelTypes), url: url)) },
                loadTuningValue: { tuning }, calendar: calendar, master: master
            ).entries[0].drawnBacteria.count == 21)
    }

    /// Widget の入れ物は、App Group の場所が取れない時に既定の場所へ戻さずに投げる (空の保存データを開いて、記録が無いと誤って描かないため)。場所がある時はその場所の記録を読める。
    @Test func sharedContainerThrowsWithoutAppGroup() throws {
        #expect(throws: SharedRecordStoreError.appGroupUnavailable) {
            try makeSharedModelContainer(sharedStoreURL: nil)
        }
        let url = URL.temporaryDirectory.appending(path: "KingramWidgetTests-\(UUID().uuidString).store")
        #expect(try makeSharedModelContainer(sharedStoreURL: url).configurations.first?.url == url)
    }

    /// 記録の入れ物を開けない時は、空の腸と記録をうながす文を出し、30 分後に読み直してもらう。
    @Test func loadTimelineFallsBackWhenContainerFails() {
        /// テストで投げる失敗
        struct ExpectedFailure: Error {}
        let timeline = loadKingramWidgetTimeline(
            now: now, makeContainer: { throw ExpectedFailure() }, loadTuningValue: { tuning }, calendar: calendar, master: master)
        #expect(timeline.entries.map(\.date) == [now])
        #expect(timeline.entries[0].drawnBacteria.isEmpty)
        #expect(kingramWidgetMessage(entry: timeline.entries[0]) == noMealMessage)
        #expect(timeline.policy == .after(now.addingTimeInterval(30 * 60)))
    }

    /// 調整値を読めない時も、空の腸を出して 30 分後に読み直してもらう。
    @Test func loadTimelineFallsBackWhenTuningFails() throws {
        /// テストで投げる失敗
        struct ExpectedFailure: Error {}
        let container = try makeModelContainer(isStoredInMemoryOnly: true)
        let timeline = loadKingramWidgetTimeline(
            now: now, makeContainer: { container }, loadTuningValue: { throw ExpectedFailure() }, calendar: calendar, master: master)
        #expect(timeline.entries.map(\.date) == [now])
        #expect(timeline.policy == .after(now.addingTimeInterval(30 * 60)))
    }

    // MARK: - 共有の保存の場所

    /// App Group の場所がある時は、記録をその場所のファイルに置く。
    @Test func recordStoreUsesSharedURLWhenAvailable() {
        let url = URL(filePath: "/tmp/KingramWidgetTests/Kingram.store")
        #expect(recordStoreConfiguration(schema: Schema(recordModelTypes), isStoredInMemoryOnly: false, sharedStoreURL: url).url == url)
    }

    /// App Group の場所が取れない時は、App Group の外のアプリだけの既定の場所に置く。メモリの中だけの時は場所を使わない。
    @Test func recordStoreFallsBackWhenSharedURLIsMissing() {
        let fallback = recordStoreConfiguration(schema: Schema(recordModelTypes), isStoredInMemoryOnly: false, sharedStoreURL: nil)
        #expect(!fallback.isStoredInMemoryOnly)
        #expect(fallback.url.lastPathComponent == "default.store")
        #expect(fallback.url != sharedRecordStoreURL())
        #expect(recordStoreConfiguration(schema: Schema(recordModelTypes), isStoredInMemoryOnly: true, sharedStoreURL: URL(filePath: "/tmp/x.store")).isStoredInMemoryOnly)
    }

    /// 共有の設定は App Group の名前で開く。開けない名前 (アプリの bundle ID) の時はアプリだけの端末の設定に戻す。
    @Test func sharedUserDefaultsFallsBackToStandard() throws {
        #expect(sharedUserDefaults() !== UserDefaults.standard)
        #expect(sharedUserDefaults(suiteName: try #require(Bundle.main.bundleIdentifier)) === UserDefaults.standard)
    }

    /// テストを動かすアプリ (CI と Makefile はその場の署名 `CODE_SIGN_IDENTITY=-` で作る) で、アプリと Widget が共有する保存の場所 (App Group) が取れる。署名しないビルドでは取れず、このテストが落ちる。
    /// 取れない時は、アプリは記録をアプリだけの場所に置き、Widget は記録を読めない (`makeModelContainer`)。
    @Test func appGroupContainerIsAvailable() {
        #expect(sharedRecordStoreURL() != nil)
    }
}
