import Foundation
import Testing

@testable import Kingram

/// 集めた菌の数の計算のテスト。期待値を手で数えられるように、テストのための小さな同梱のデータを使う。
struct CollectedBacteriaTests {
    /// 線: 育菌の食材 → n1 → b1・b2、補菌の食材 → n2 → b3、2 本の線で b2 に届く食材 → n1・n3 → b1・b2。
    /// b1 → m1 → e1・e2、b2 → m1・m2 → (e1・e2)・e2、b4 → (無い代謝物)・m3 → (無い作用)・e3。
    /// 印はあるが線の無い食材と、無い栄養素を指す線を持つ補菌の食材もある。
    let master = Master(
        foods: [
            Food(id: "food:test:grow", name: "育菌の食材", fiberGramsPer100g: 5, role: .grow, nutrientIDs: ["n1"], isCommon: true),
            Food(id: "food:test:add", name: "補菌の食材", fiberGramsPer100g: 9, role: .add, nutrientIDs: ["n2"], isCommon: true),
            Food(id: "food:test:none", name: "印の無い食材", fiberGramsPer100g: 3, role: nil, nutrientIDs: ["n1"], isCommon: true),
            Food(id: "food:test:two-paths", name: "2 本の線で同じ菌に届く食材", fiberGramsPer100g: 10, role: .grow, nutrientIDs: ["n1", "n3"], isCommon: true),
            Food(id: "food:test:no-links", name: "印はあるが線の無い食材", fiberGramsPer100g: 5, role: .grow, nutrientIDs: [], isCommon: true),
            Food(id: "food:test:grow-without-fiber", name: "食物繊維の無い育菌の食材", fiberGramsPer100g: 0, role: .grow, nutrientIDs: ["n1", "n2"], isCommon: true),
            Food(id: "food:test:missing-nutrient", name: "無い栄養素を指す線を持つ補菌の食材", fiberGramsPer100g: 0, role: .add, nutrientIDs: ["n-removed", "n2"], isCommon: true),
        ],
        nutrients: [
            Nutrient(id: "n1", name: "栄養素 1", bacteriumIDs: ["b1", "b2"]),
            Nutrient(id: "n2", name: "栄養素 2", bacteriumIDs: ["b3"]),
            Nutrient(id: "n3", name: "栄養素 3", bacteriumIDs: ["b2"]),
        ],
        bacteria: [
            Bacterium(id: "b1", name: "菌 1", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m1"]),
            Bacterium(id: "b2", name: "菌 2", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m1", "m2"]),
            Bacterium(id: "b3", name: "菌 3", colorHex: "#000000", shape: .rod, metaboliteIDs: []),
            Bacterium(id: "b4", name: "菌 4", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m-removed", "m3"]),
        ],
        metabolites: [
            Metabolite(id: "m1", name: "代謝物 1", effectIDs: ["e1", "e2"]),
            Metabolite(id: "m2", name: "代謝物 2", effectIDs: ["e2"]),
            Metabolite(id: "m3", name: "代謝物 3", effectIDs: ["e-removed", "e3"]),
        ],
        effects: [
            Effect(id: "e1", name: "作用 1", summary: ""),
            Effect(id: "e2", name: "作用 2", summary: ""),
            Effect(id: "e3", name: "作用 3", summary: ""),
        ]
    )

    /// 計算に効く 5 つの調整値だけを、手で数えやすい値にした調整値。
    func makeTuning(
        bacteriaPerFiberGram: Double = 4, bacteriaPerTenGramsOfAddFood: Double = 0.7, bacteriaPerTenGramsOfGrowFoodWithoutFiber: Double = 0.7,
        bacteriaPerBacteriumOfMealWithoutGrams: Double = 1, stoolDepartureRatio: Double = 0.3
    ) -> Tuning {
        Tuning(
            bacteriaPerFiberGram: bacteriaPerFiberGram,
            bacteriaPerTenGramsOfAddFood: bacteriaPerTenGramsOfAddFood,
            bacteriaPerTenGramsOfGrowFoodWithoutFiber: bacteriaPerTenGramsOfGrowFoodWithoutFiber,
            bacteriaPerBacteriumOfMealWithoutGrams: bacteriaPerBacteriumOfMealWithoutGrams,
            stoolDepartureRatio: stoolDepartureRatio,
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
    }

    /// 期間の起点。
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    /// 起点から 1 日の期間。
    var day: DateInterval { DateInterval(start: start, duration: 24 * 60 * 60) }

    /// 起点から `minutes` 分後の時刻を返す。
    func at(minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// Double の掛け算・割り算の丸めの誤差を吸収して比べる。0.000001: 画面に出す「匹」(整数) より十分小さい幅
    func expectClose(actual: [Bacterium.ID: Double], expected: [Bacterium.ID: Double], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(Set(actual.keys) == Set(expected.keys), sourceLocation: sourceLocation)
        for (id, value) in expected {
            #expect(abs((actual[id] ?? .nan) - value) < 0.000001, "\(id): \(actual[id] ?? .nan) != \(value)", sourceLocation: sourceLocation)
        }
    }

    // MARK: - 食べたもの 1 件

    /// 育菌の食材は、食物繊維の量 × 食物繊維 1 g あたりの数を、たどれる菌に等分する。
    /// 100 g あたり 5 g の食材を 200 g → 食物繊維 10 g → 40 匹 → b1・b2 に 20 匹ずつ。
    @Test func growFoodSplitsFiberBasedCountAcrossReachableBacteria() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: 200), master: master, tuning: makeTuning()), expected: ["b1": 20, "b2": 20])
    }

    /// 補菌の食材は、食物繊維ではなく食べた量で決まる。45 g → 4.5 × 0.7 = 3.15 匹。
    @Test func addFoodCountsByEatenGrams() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:add", grams: 45), master: master, tuning: makeTuning()), expected: ["b3": 3.15])
    }

    /// 食物繊維の無い育菌の食材 (魚) は、食物繊維ではなく食べた量で決まり、たどれる菌に等分する。
    /// 60 g → 6 × 0.7 = 4.2 匹 → b1・b2・b3 に 1.4 匹ずつ。食物繊維の量 (0 g) で数えると 0 匹になる。
    @Test func growFoodWithoutFiberCountsByEatenGrams() {
        expectClose(
            actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow-without-fiber", grams: 60), master: master, tuning: makeTuning()),
            expected: ["b1": 1.4, "b2": 1.4, "b3": 1.4])
        expectClose(
            actual: collectedBacteria(
                meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow-without-fiber", grams: 60), master: master,
                tuning: makeTuning(bacteriaPerTenGramsOfAddFood: 5, bacteriaPerTenGramsOfGrowFoodWithoutFiber: 3)),
            expected: ["b1": 6, "b2": 6, "b3": 6])
    }

    /// 印の無い食材では、線が菌に届いていても集まらない。
    @Test func foodWithoutRoleCollectsNothing() {
        #expect(collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:none", grams: 300), master: master, tuning: makeTuning()).isEmpty)
    }

    /// 同梱のデータに無い食材の記録では集まらない (食材を同梱のデータから外した後の記録)。
    @Test func unknownFoodCollectsNothing() {
        #expect(collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:removed", grams: 100), master: master, tuning: makeTuning()).isEmpty)
    }

    /// 0 g の記録では 0 匹になる。
    @Test func zeroGramsCollectsZero() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: 0), master: master, tuning: makeTuning()), expected: ["b1": 0, "b2": 0])
    }

    /// 2 本の線で同じ菌に届いても、菌の数で等分する (二重に数えない)。食物繊維 10 g → 40 匹 → b1・b2 に 20 匹ずつ。
    @Test func bacteriumReachedByTwoPathsIsCountedOnce() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:two-paths", grams: 100), master: master, tuning: makeTuning()), expected: ["b1": 20, "b2": 20])
    }

    /// 印があっても、菌までたどれる線が無い食材では集まらない。
    @Test func foodWithRoleButNoLinksCollectsNothing() {
        #expect(collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:no-links", grams: 200), master: master, tuning: makeTuning()).isEmpty)
    }

    /// 同梱のデータに無い栄養素を指す線は飛ばし、残りの線でたどれる菌に分ける。45 g → 3.15 匹 → b3 だけ。
    @Test func linkToMissingNutrientIsSkipped() {
        expectClose(
            actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:missing-nutrient", grams: 45), master: master, tuning: makeTuning()),
            expected: ["b3": 3.15])
    }

    /// 調整値を変えると、集まる数が変わる。
    @Test func changingTuningChangesMealResult() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: 200), master: master, tuning: makeTuning(bacteriaPerFiberGram: 8)), expected: ["b1": 40, "b2": 40])
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:add", grams: 45), master: master, tuning: makeTuning(bacteriaPerTenGramsOfAddFood: 2)), expected: ["b3": 9])
    }

    // MARK: - 量を入れずに記録した食べたもの 1 件

    /// 量の無い育菌の食材は、たどれる菌のそれぞれに調整値の数 (既定 1 匹) が集まる。b1・b2 の 2 種類 → 1 匹ずつ。
    @Test func growFoodWithoutGramsCollectsTuningCountPerReachableBacterium() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: nil), master: master, tuning: makeTuning()), expected: ["b1": 1, "b2": 1])
    }

    /// 量の無い補菌の食材も、食べた量ではなく、たどれる菌のそれぞれに調整値の数が集まる。b3 の 1 種類 → 1 匹。
    @Test func addFoodWithoutGramsCollectsTuningCountPerReachableBacterium() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:add", grams: nil), master: master, tuning: makeTuning()), expected: ["b3": 1])
    }

    /// 量の無い食べたものでも、2 本の線で届く菌は 1 種類として 1 回だけ数える。b1・b2 → 1 匹ずつ。
    @Test func bacteriumReachedByTwoPathsIsCountedOnceWithoutGrams() {
        expectClose(actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:two-paths", grams: nil), master: master, tuning: makeTuning()), expected: ["b1": 1, "b2": 1])
    }

    /// 量の無い食べたものでも、印の無い食材・線の無い食材・同梱のデータに無い食材では集まらない。
    @Test func foodsThatCollectNothingStillCollectNothingWithoutGrams() {
        for foodID in ["food:test:none", "food:test:no-links", "food:test:removed"] {
            #expect(collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: foodID, grams: nil), master: master, tuning: makeTuning()).isEmpty, "\(foodID) で集まった")
        }
    }

    /// 量の無い食べたものの数は、量の調整値ではなく、量の無い時の調整値だけで変わる。
    @Test func changingTuningForMealWithoutGramsChangesOnlyItsResult() {
        expectClose(
            actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: nil), master: master, tuning: makeTuning(bacteriaPerBacteriumOfMealWithoutGrams: 2.5)),
            expected: ["b1": 2.5, "b2": 2.5])
        expectClose(
            actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: nil), master: master, tuning: makeTuning(bacteriaPerFiberGram: 8, bacteriaPerTenGramsOfAddFood: 2)),
            expected: ["b1": 1, "b2": 1])
        expectClose(
            actual: collectedBacteria(meal: MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: 200), master: master, tuning: makeTuning(bacteriaPerBacteriumOfMealWithoutGrams: 2.5)),
            expected: ["b1": 20, "b2": 20])
    }

    /// 同梱のデータで、量の無いごぼうはイヌリンと不溶性食物繊維からたどれる 7 つの菌 (乳酸菌は両方から届くが 1 つに数える) に 1 匹ずつ集まる (量を入れた 100 g の 3.257… 匹ずつより少ない)。
    @Test func burdockWithoutGramsWithBundledMaster() throws {
        expectClose(
            actual: collectedBacteria(
                meal: MealRecord(eatenDateTime: start, foodID: "food:mext-8-2023:06084", grams: nil),
                master: try loadBundledJSON(type: Master.self, resource: "Master"),
                tuning: makeTuning()
            ),
            expected: [
                "bacterium:genus:bifidobacterium": 1,
                "bacterium:genus:lactobacillus": 1,
                "bacterium:genus:ruminococcus": 1,
                "bacterium:genus:blautia": 1,
                "bacterium:genus:bacteroides": 1,
                "bacterium:genus:faecalibacterium": 1,
                "bacterium:genus:anaerostipes": 1,
            ])
    }

    /// 同梱のデータで、見本のごぼう 100 g は 食物繊維 5.7 g × 4 = 22.8 匹 を、イヌリンと不溶性食物繊維からたどれる 7 つの菌に 22.8 / 7 匹ずつ分ける。
    @Test func burdockWithBundledMaster() throws {
        expectClose(
            actual: collectedBacteria(
                meal: MealRecord(eatenDateTime: start, foodID: "food:mext-8-2023:06084", grams: 100),
                master: try loadBundledJSON(type: Master.self, resource: "Master"),
                tuning: makeTuning()
            ),
            expected: [
                "bacterium:genus:bifidobacterium": 22.8 / 7,
                "bacterium:genus:lactobacillus": 22.8 / 7,
                "bacterium:genus:ruminococcus": 22.8 / 7,
                "bacterium:genus:blautia": 22.8 / 7,
                "bacterium:genus:bacteroides": 22.8 / 7,
                "bacterium:genus:faecalibacterium": 22.8 / 7,
                "bacterium:genus:anaerostipes": 22.8 / 7,
            ])
    }

    // MARK: - 期間

    /// 量の無い食べたものも期間の数に足し、うんちの旅立ちを引く。
    /// 量の無い育菌の食材で b1・b2 に 1 匹ずつ、うんちで 3 割が旅立って 0.7 匹ずつ、その後の育菌の食材 200 g で 20 匹ずつ足して 20.7 匹ずつ。
    @Test func mealWithoutGramsIsCountedInIntervalAndDeparts() {
        expectClose(
            actual: collectedBacteria(
                meals: [
                    MealRecord(eatenDateTime: at(minutes: 10), foodID: "food:test:grow", grams: nil),
                    MealRecord(eatenDateTime: at(minutes: 30), foodID: "food:test:grow", grams: 200),
                ],
                stools: [StoolRecord(passedDateTime: at(minutes: 20), form: .banana)],
                interval: day,
                master: master,
                tuning: makeTuning()
            ),
            expected: ["b1": 20.7, "b2": 20.7])
    }

    /// うんちでは、その時点で集めた数のうち旅立ちの割合が出ていき、その後の食べたものはそのまま足される。
    /// 20・20 → うんちで 30% 旅立ち 14・14 → 補菌 3.15 を足す。
    @Test func stoolDepartsRatioOfCountsAtThatTime() {
        expectClose(
            actual: collectedBacteria(
                meals: [
                    MealRecord(eatenDateTime: at(minutes: 60), foodID: "food:test:grow", grams: 200),
                    MealRecord(eatenDateTime: at(minutes: 180), foodID: "food:test:add", grams: 45),
                ],
                stools: [StoolRecord(passedDateTime: at(minutes: 120), form: .banana)],
                interval: day, master: master, tuning: makeTuning()
            ), expected: ["b1": 14, "b2": 14, "b3": 3.15])
    }

    /// うんちが 2 回なら 2 回旅立つ。20 → 14 → 9.8。
    @Test func eachStoolDepartsAgain() {
        expectClose(
            actual: collectedBacteria(
                meals: [MealRecord(eatenDateTime: at(minutes: 10), foodID: "food:test:grow", grams: 200)],
                stools: [StoolRecord(passedDateTime: at(minutes: 30), form: .soft), StoolRecord(passedDateTime: at(minutes: 20), form: .hard)],
                interval: day, master: master, tuning: makeTuning()
            ), expected: ["b1": 9.8, "b2": 9.8])
    }

    /// 旅立ちの割合を変えると結果が変わる。20 → 50% 旅立ち 10。
    @Test func changingDepartureRatioChangesResult() {
        expectClose(
            actual: collectedBacteria(
                meals: [MealRecord(eatenDateTime: at(minutes: 10), foodID: "food:test:grow", grams: 200)],
                stools: [StoolRecord(passedDateTime: at(minutes: 20), form: .banana)],
                interval: day, master: master, tuning: makeTuning(stoolDepartureRatio: 0.5)
            ), expected: ["b1": 10, "b2": 10])
    }

    /// 同じ菌に届く食べたものが、うんちの前後に 1 件ずつあると、前の分だけ旅立ち、後の分はそのまま足される。
    /// 前の育菌 20・20 → うんちで 30% 旅立ち 14・14 → 後の育菌 (2 本の線) 20・20 を足して 34・34。
    @Test func mealsForSameBacteriumAreSummedAroundStool() {
        expectClose(
            actual: collectedBacteria(
                meals: [
                    MealRecord(eatenDateTime: at(minutes: 10), foodID: "food:test:grow", grams: 200),
                    MealRecord(eatenDateTime: at(minutes: 30), foodID: "food:test:two-paths", grams: 100),
                ],
                stools: [StoolRecord(passedDateTime: at(minutes: 20), form: .banana)],
                interval: day, master: master, tuning: makeTuning()
            ),
            expected: ["b1": 34, "b2": 34])
    }

    /// 旅立ちの割合が 0 ならうんちで減らず、1 ならその時点の菌が全部旅立ち、その後の食べたものだけが残る。
    @Test func departureRatioBoundaries() {
        let meals = [
            MealRecord(eatenDateTime: at(minutes: 10), foodID: "food:test:grow", grams: 200),
            MealRecord(eatenDateTime: at(minutes: 30), foodID: "food:test:add", grams: 45),
        ]
        let stools = [StoolRecord(passedDateTime: at(minutes: 20), form: .banana)]
        expectClose(
            actual: collectedBacteria(meals: meals, stools: stools, interval: day, master: master, tuning: makeTuning(stoolDepartureRatio: 0)),
            expected: ["b1": 20, "b2": 20, "b3": 3.15])
        expectClose(
            actual: collectedBacteria(meals: meals, stools: stools, interval: day, master: master, tuning: makeTuning(stoolDepartureRatio: 1)),
            expected: ["b1": 0, "b2": 0, "b3": 3.15])
    }

    /// 食べたものより前のうんちは、後から集めた菌を減らさない。
    @Test func stoolBeforeMealsDepartsNothing() {
        expectClose(
            actual: collectedBacteria(
                meals: [MealRecord(eatenDateTime: at(minutes: 60), foodID: "food:test:grow", grams: 200)],
                stools: [StoolRecord(passedDateTime: at(minutes: 30), form: .banana)],
                interval: day, master: master, tuning: makeTuning()
            ), expected: ["b1": 20, "b2": 20])
    }

    /// 同じ時刻の食べたものとうんちは、食べたものを先に数える。20 → 14。
    @Test func mealAtSameTimeAsStoolIsCountedFirst() {
        expectClose(
            actual: collectedBacteria(
                meals: [MealRecord(eatenDateTime: at(minutes: 60), foodID: "food:test:grow", grams: 200)],
                stools: [StoolRecord(passedDateTime: at(minutes: 60), form: .banana)],
                interval: day, master: master, tuning: makeTuning()
            ), expected: ["b1": 14, "b2": 14])
    }

    /// 期間は起点を含み終点を含まない。期間の外の食べたものとうんちは数えない。
    @Test func recordsOutsideIntervalAreIgnored() {
        expectClose(
            actual: collectedBacteria(
                meals: [
                    MealRecord(eatenDateTime: start, foodID: "food:test:grow", grams: 200),
                    MealRecord(eatenDateTime: start.addingTimeInterval(-1), foodID: "food:test:add", grams: 100),
                    MealRecord(eatenDateTime: day.end, foodID: "food:test:add", grams: 100),
                ],
                stools: [StoolRecord(passedDateTime: day.end, form: .banana), StoolRecord(passedDateTime: start.addingTimeInterval(-60), form: .banana)],
                interval: day, master: master, tuning: makeTuning()
            ), expected: ["b1": 20, "b2": 20])
    }

    /// 記録が無い期間は空。
    @Test func emptyRecordsCollectNothing() {
        #expect(collectedBacteria(meals: [], stools: [], interval: day, master: master, tuning: makeTuning()).isEmpty)
    }

    // MARK: - 健康への作用

    /// 領域ごとの内訳は、線で届く菌を 1 回ずつ、同梱のデータの順に返す (b2 は m1・m2 の 2 本で e2 に届くが 1 回)。集めていない菌は 0 匹で残る。
    @Test func effectBacteriumCountsListReachableBacteriaOnce() {
        let counts = master.effects.map { effectBacteriumCounts(effect: $0, collected: ["b1": 10, "b3": 7], master: master) }
        #expect(counts.map { $0.map(\.bacterium.id) } == [["b1", "b2"], ["b1", "b2"], ["b4"]])
        #expect(counts.map { $0.map(\.count) } == [[10, 0], [10, 0], [0]])
    }

    /// 数は菌ごとに四捨五入する。
    @Test(arguments: [(2.4, 2), (2.5, 3), (0.49, 0), (110.0, 110)])
    func effectBacteriumCountsAreRoundedPerBacterium(count: Double, expected: Int) {
        #expect(effectBacteriumCounts(effect: master.effects[0], collected: ["b1": count, "b2": count], master: master).map(\.count) == [expected, expected])
    }

    /// 同梱のデータに無い菌は内訳に出ない。無い代謝物・無い作用への線を持つ菌 (b4) は、残りの線で届く領域にだけ出る。
    @Test func effectBacteriumCountsIgnoreMissingData() {
        #expect(effectBacteriumCounts(effect: master.effects[0], collected: ["b-removed": 10, "b4": 6], master: master).map(\.count) == [0, 0])
        #expect(effectBacteriumCounts(effect: master.effects[2], collected: ["b-removed": 10, "b4": 6], master: master).map(\.count) == [6])
    }

    /// 菌につながる食材は、食べたもののうち線で届くものだけを、同梱のデータの順に返す。同梱のデータに無い食材は出ない。
    @Test func eatenFoodsLinkedToBacteriumListsOnlyEatenAndLinkedFoods() {
        let eaten: Set<Food.ID> = ["food:test:two-paths", "food:test:add", "food:test:grow", "food:test:no-links", "food:test:removed"]
        #expect(eatenFoodsLinkedToBacterium(bacterium: master.bacteria[1], eatenFoodIDs: eaten, master: master).map(\.id) == ["food:test:grow", "food:test:two-paths"])
        #expect(eatenFoodsLinkedToBacterium(bacterium: master.bacteria[2], eatenFoodIDs: eaten, master: master).map(\.id) == ["food:test:add"])
        #expect(eatenFoodsLinkedToBacterium(bacterium: master.bacteria[0], eatenFoodIDs: ["food:test:add"], master: master).isEmpty)
    }
}
