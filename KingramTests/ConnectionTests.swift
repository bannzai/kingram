import Foundation
import Testing

@testable import Kingram

/// つながりの線と、食材を選んだ時に光る道筋のテスト。
struct ConnectionTests {
    /// 線: f1 → n1・n2、n1 → b1、n2 → b2、b1 → m1、b2 → (無し)、m1 → e1。
    /// f2 → n3 → b3 → m2 → e2 で、n3 は b1 にも線を持つ (f2 の道筋は f1 の道筋の一部 b1・m1・e1 にも届く)。
    /// どの食材からも届かない菌 b4 → m3 → e3 と、無い栄養素を指す線を持つ食材 f3 もある。
    let master = Master(
        foods: [
            Food(id: "f1", name: "食材 1", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n1", "n2"], isCommon: true),
            Food(id: "f2", name: "食材 2", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n3"], isCommon: true),
            Food(id: "f3", name: "食材 3", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n-removed"], isCommon: true),
        ],
        nutrients: [
            Nutrient(id: "n1", name: "栄養素 1", bacteriumIDs: ["b1"]),
            Nutrient(id: "n2", name: "栄養素 2", bacteriumIDs: ["b2"]),
            Nutrient(id: "n3", name: "栄養素 3", bacteriumIDs: ["b3", "b1"]),
        ],
        bacteria: [
            Bacterium(id: "b1", name: "菌 1", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m1"]),
            Bacterium(id: "b2", name: "菌 2", colorHex: "#000000", shape: .rod, metaboliteIDs: []),
            Bacterium(id: "b3", name: "菌 3", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m2"]),
            Bacterium(id: "b4", name: "菌 4", colorHex: "#000000", shape: .rod, metaboliteIDs: ["m3"]),
        ],
        metabolites: [
            Metabolite(id: "m1", name: "代謝物 1", effectIDs: ["e1"]),
            Metabolite(id: "m2", name: "代謝物 2", effectIDs: ["e2"]),
            Metabolite(id: "m3", name: "代謝物 3", effectIDs: ["e3"]),
        ],
        effects: [
            Effect(id: "e1", name: "作用 1", summary: ""),
            Effect(id: "e2", name: "作用 2", summary: ""),
            Effect(id: "e3", name: "作用 3", summary: ""),
        ]
    )

    /// 線は 食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用 の段の順に、段の中はデータの並びの順で、全て返る。
    @Test func linesAreListedTierByTierInDataOrder() {
        #expect(
            connectionLines(master: master).map { "\($0.from)>\($0.to)" } == [
                "f1>n1", "f1>n2", "f2>n3", "f3>n-removed",
                "n1>b1", "n2>b2", "n3>b3", "n3>b1",
                "b1>m1", "b3>m2", "b4>m3",
                "m1>e1", "m2>e2", "m3>e3",
            ])
    }

    /// 食材 1 を選ぶと、食材 1 から線をたどって届く要素だけが光り、ほかの食材とどこからも届かない要素は光らない。
    @Test func selectingFoodLightsOnlyItsPath() {
        #expect(reachableConnectionNodeIDs(foodIDs: ["f1"], master: master) == ["f1", "n1", "n2", "b1", "b2", "m1", "e1"])
    }

    /// 食材 2 を選ぶと、別の栄養素を通って食材 1 の道筋の一部 (b1 → m1 → e1) にも届く。
    @Test func pathMergesIntoSharedBacterium() {
        #expect(reachableConnectionNodeIDs(foodIDs: ["f2"], master: master) == ["f2", "n3", "b3", "b1", "m2", "m1", "e2", "e1"])
    }

    /// 無い栄養素を指す線しか持たない食材を選ぶと、食材自身と線の先の ID のほかは光らない (描く側は無い ID の要素と線を描かない)。
    @Test func foodWithMissingNutrientLightsNothingElse() {
        #expect(reachableConnectionNodeIDs(foodIDs: ["f3"], master: master) == ["f3", "n-removed"])
    }

    /// 菌が減る方向の線は、たどっている食材から出るものだけを食材の順で返し、たどっていない食材の線は返さない。
    /// 減る方向の線は光る道筋 (`reachableConnectionNodeIDs`) にも、増える方向の線 (`connectionLines`) にも入らない (集めた菌に数えないため)。
    @Test func decreaseLinesAreDrawnOnlyFromShownFoodsAndDoNotLightPath() {
        var master = master
        master.foods.append(Food(id: "meat", name: "肉", fiberGramsPer100g: 0, role: nil, nutrientIDs: [], decreasedBacteriumIDs: ["b2", "b4"], isCommon: true))
        #expect(drawnConnectionDecreaseLines(master: master, shownFoodIDs: ["meat", "f1"]).map { "\($0.from)>\($0.to)" } == ["meat>b2", "meat>b4"])
        // 似ているが返さない側: 肉をたどっていない時 (食材 1 だけ・何も選んでいない時) は、肉の減る方向の線を返さない
        #expect(drawnConnectionDecreaseLines(master: master, shownFoodIDs: ["f1"]).isEmpty)
        #expect(drawnConnectionDecreaseLines(master: master, shownFoodIDs: []).isEmpty)
        #expect(reachableConnectionNodeIDs(foodIDs: ["meat"], master: master) == ["meat"])
        #expect(!connectionLines(master: master).contains { $0.from == "meat" })
    }

    /// 段の要素の見え方: 光っている要素は、菌が減る方向の線の先でも光っている方を出す (同じ期間に肉と、その菌を増やす食材を食べた時)。
    /// 光っていない時だけ、減る方向の線の先を減る方向として出し、どちらでもなければ薄くする。
    @Test func litWinsOverDecreasedInNodeAppearance() {
        #expect(connectionNodeAppearance(isLit: true, isDecreased: true) == .lit)
        #expect(connectionNodeAppearance(isLit: true, isDecreased: false) == .lit)
        #expect(connectionNodeAppearance(isLit: false, isDecreased: true) == .decreased)
        #expect(connectionNodeAppearance(isLit: false, isDecreased: false) == .dimmed)
    }

    /// 菌が減る方向のカードに出す菌は、同梱のデータの菌の順で返す。線を持たない食材 (nil) と、空の線を持つ食材 ([]) は空を返し、カードを出さない。
    @Test func decreasedBacteriaFollowMasterOrderAndAreEmptyWithoutLines() {
        #expect(decreasedBacteria(food: Food(id: "meat", name: "肉", fiberGramsPer100g: 0, role: nil, nutrientIDs: [], decreasedBacteriumIDs: ["b4", "b2"], isCommon: true), master: master).map(\.id) == ["b2", "b4"])
        #expect(decreasedBacteria(food: Food(id: "meat", name: "肉", fiberGramsPer100g: 0, role: nil, nutrientIDs: [], decreasedBacteriumIDs: [], isCommon: true), master: master).isEmpty)
        #expect(decreasedBacteria(food: Food(id: "meat", name: "肉", fiberGramsPer100g: 0, role: nil, nutrientIDs: [], decreasedBacteriumIDs: nil, isCommon: true), master: master).isEmpty)
    }

    /// 食材の段には、1 品ずつ選んだ食材の全てと、見ている期間に食べた成分表から作った食材だけを、同梱のデータの順で並べる。食べていない成分表から作った食材は並べない。
    @Test func tierFoodsAreCommonFoodsAndEatenFoods() {
        var master = master
        master.foods.insert(Food(id: "g1", name: "成分表の食材 1", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n1"], isCommon: false), at: 1)
        master.foods.append(Food(id: "g2", name: "成分表の食材 2", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false))
        #expect(connectionTierFoods(master: master, eatenFoodIDs: []).map(\.id) == ["f1", "f2", "f3"])
        #expect(connectionTierFoods(master: master, eatenFoodIDs: ["g2", "g1"]).map(\.id) == ["f1", "g1", "f2", "f3", "g2"])
        #expect(connectionTierFoods(master: master, eatenFoodIDs: ["f2", "removed"]).map(\.id) == ["f1", "f2", "f3"])
    }

    /// 同梱のデータでは、何も食べていない時の食材の段は 1 品ずつ選んだ食材だけで、成分表から作った食材は並ばない。
    @Test func bundledTierWithoutMealsHasOnlyCommonFoods() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let tierFoods = connectionTierFoods(master: master, eatenFoodIDs: [])
        #expect(tierFoods.map(\.id) == master.foods.filter { $0.isCommon }.map(\.id))
        #expect(tierFoods.count < master.foods.count)
        #expect(tierFoods.first?.id == "food:mext-8-2023:06084")
    }

    /// 同梱のデータの全ての食材で、光る要素が、同梱のデータの線 (各段の `〜IDs`) を段ごとにたどった結果と一致する。
    /// 期待値は `connectionLines` を使わず、各段の配列を直接たどって求める。
    @Test func bundledDataPathsMatchLinesOfEachTier() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        #expect(!master.foods.isEmpty)
        for food in master.foods {
            let nutrientIDs = Set(food.nutrientIDs)
            let bacteriumIDs = Set(master.nutrients.filter { nutrientIDs.contains($0.id) }.flatMap(\.bacteriumIDs))
            let metaboliteIDs = Set(master.bacteria.filter { bacteriumIDs.contains($0.id) }.flatMap(\.metaboliteIDs))
            #expect(
                reachableConnectionNodeIDs(foodIDs: [food.id], master: master)
                    == Set([food.id]).union(nutrientIDs).union(bacteriumIDs).union(metaboliteIDs)
                    .union(master.metabolites.filter { metaboliteIDs.contains($0.id) }.flatMap(\.effectIDs)),
                "\(food.name) の光る道筋が線をたどった結果と違う"
            )
        }
    }

    /// 同梱のデータのごぼうを選ぶと、イヌリンと不溶性食物繊維を通る道筋が光り、ごぼうの線が届かない補菌の栄養素 (生きた乳酸菌) は光らない。
    @Test func bundledBurdockLightsInulinButNotLiveLactobacillus() throws {
        let lit = reachableConnectionNodeIDs(foodIDs: ["food:mext-8-2023:06084"], master: try loadBundledJSON(type: Master.self, resource: "Master"))
        #expect(lit.contains("nutrient:kingram:inulin"))
        #expect(lit.contains("nutrient:kingram:insoluble-fiber"))
        #expect(!lit.contains("nutrient:kingram:live-lactic-acid-bacteria"))
        #expect(!lit.contains(where: { $0.hasPrefix("food:") && $0 != "food:mext-8-2023:06084" }))
    }

    /// 同梱のデータで食物繊維の種類が違う食材は、光る道筋が違う。押麦 (水溶性 4.3 g が不溶性 3.6 g より多い) は水溶性食物繊維を通ってビフィズス菌に届き、
    /// キャベツ (水溶性 0.4 g が水溶性と不溶性の和 1.8 g の 3 割に届かない) は不溶性食物繊維だけを通り、ビフィズス菌に届かない。
    @Test func bundledFoodsWithDifferentFiberTypesLightDifferentPaths() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let barley = reachableConnectionNodeIDs(foodIDs: ["food:mext-8-2023:01006"], master: master)
        let cabbage = reachableConnectionNodeIDs(foodIDs: ["food:mext-8-2023:06061"], master: master)
        #expect(barley.contains("nutrient:kingram:soluble-fiber") && !barley.contains("nutrient:kingram:insoluble-fiber"))
        #expect(barley.contains("bacterium:genus:bifidobacterium"))
        #expect(cabbage.contains("nutrient:kingram:insoluble-fiber") && !cabbage.contains("nutrient:kingram:soluble-fiber"))
        #expect(!cabbage.contains("bacterium:genus:bifidobacterium"))
    }

    /// 描く線は、選んでいる食材 1 から出る線と、食材でない段から出る線の全て。選んでいない食材 2・3 から出る線は描かない。
    @Test func drawnLinesKeepOnlyShownFoodAmongFoods() {
        #expect(
            drawnConnectionLines(master: master, shownFoodIDs: ["f1"]).map { "\($0.from)>\($0.to)" } == [
                "f1>n1", "f1>n2",
                "n1>b1", "n2>b2", "n3>b3", "n3>b1",
                "b1>m1", "b3>m2", "b4>m3",
                "m1>e1", "m2>e2", "m3>e3",
            ])
    }

    /// たどっている食材が無い時は、食材の段から出る線を 1 本も描かない。
    @Test func drawnLinesWithoutShownFoodHaveNoFoodLines() {
        #expect(!drawnConnectionLines(master: master, shownFoodIDs: []).contains { $0.from.hasPrefix("f") })
        #expect(drawnConnectionLines(master: master, shownFoodIDs: []).count == 10)
    }

    /// 描く順は、光らない線を先に、光る線を後に並べ、それぞれの中は描く線の順のまま。光るのは光る要素 (食材 1 から届く要素) から出る線だけ。
    @Test func drawingOrderPutsLitLinesLastKeepingOrder() {
        #expect(
            connectionLinesInDrawingOrder(
                master: master,
                shownFoodIDs: ["f1"],
                litNodeIDs: reachableConnectionNodeIDs(foodIDs: ["f1"], master: master)
            ).map { "\($0.from)>\($0.to):\($0.isLit)" } == [
                "n3>b3:false", "n3>b1:false", "b3>m2:false", "b4>m3:false", "m2>e2:false", "m3>e3:false",
                "f1>n1:true", "f1>n2:true", "n1>b1:true", "n2>b2:true", "b1>m1:true", "m1>e1:true",
            ])
    }

    /// 光る要素が無い時は、全ての線が光らない線として描く線の順に並ぶ。
    @Test func drawingOrderWithNothingLitKeepsAllLinesDimmed() {
        let order = connectionLinesInDrawingOrder(master: master, shownFoodIDs: [], litNodeIDs: [])
        #expect(order.allSatisfy { !$0.isLit })
        #expect(order.map { "\($0.from)>\($0.to)" } == drawnConnectionLines(master: master, shownFoodIDs: []).map { "\($0.from)>\($0.to)" })
    }

    /// 食材 1 と食材 2 を同時にたどると (集めた菌からたどる時)、それぞれから届く要素を合わせたものが光り、たどっていない食材 3 とどこからも届かない b4・m3・e3 は光らない。
    @Test func severalFoodsLightUnionOfTheirPaths() {
        #expect(
            reachableConnectionNodeIDs(foodIDs: ["f1", "f2"], master: master)
                == reachableConnectionNodeIDs(foodIDs: ["f1"], master: master).union(reachableConnectionNodeIDs(foodIDs: ["f2"], master: master)))
        #expect(reachableConnectionNodeIDs(foodIDs: ["f1", "f2"], master: master).isDisjoint(with: ["f3", "b4", "m3", "e3"]))
    }

    /// たどる食材が無い時 (見ている期間に食べたものが無い時) は、何も光らない。
    @Test func noFoodsLightNothing() {
        #expect(reachableConnectionNodeIDs(foodIDs: [], master: master).isEmpty)
    }

    /// 食材 1 と食材 2 をたどる時は、その 2 つから出る線を描き、たどっていない食材 3 から出る線は描かない。
    @Test func drawnLinesKeepEveryShownFood() {
        #expect(drawnConnectionLines(master: master, shownFoodIDs: ["f1", "f2"]).filter { $0.from.hasPrefix("f") }.map { "\($0.from)>\($0.to)" } == ["f1>n1", "f1>n2", "f2>n3"])
    }

    /// 期間の中に食べた食材だけを、同じ食材を何回食べても 1 つにして返す。期間の始まりちょうどは入り、終わりちょうどは入らない。
    @Test func eatenFoodIDsKeepOnlyMealsInInterval() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let interval = DateInterval(start: start, duration: 7 * 24 * 60 * 60)
        #expect(
            eatenFoodIDs(
                meals: [
                    MealRecord(eatenDateTime: start, foodID: "f1", grams: nil),
                    MealRecord(eatenDateTime: start.addingTimeInterval(60), foodID: "f1", grams: 30),
                    MealRecord(eatenDateTime: start.addingTimeInterval(-1), foodID: "f2", grams: nil),
                    MealRecord(eatenDateTime: interval.end, foodID: "f3", grams: nil),
                    MealRecord(eatenDateTime: interval.end.addingTimeInterval(-1), foodID: "f-removed", grams: nil),
                ],
                interval: interval,
                master: master
            ) == ["f1", "f-removed"])
    }
}

/// つながりの画面の、光らせる起点の選び方と、集めた菌のカードの文言のテスト。
struct ShownConnectionSelectionTests {
    /// 食材を選んでいない時は、見ている期間に食べたものに道筋のある食材があれば集めた菌、無ければ先頭の食材
    @Test func defaultsToCollectedWhenSomethingWasEaten() {
        #expect(shownConnectionSelection(selectedFoodID: nil, tierFoodIDs: ["f0", "f1", "f2"], pathFoodIDs: ["f1"], firstFoodID: "f0") == .collected)
        #expect(shownConnectionSelection(selectedFoodID: nil, tierFoodIDs: ["f0", "f1", "f2"], pathFoodIDs: [], firstFoodID: "f0") == .food("f0"))
        #expect(shownConnectionSelection(selectedFoodID: nil, tierFoodIDs: ["f0", "f1", "f2"], pathFoodIDs: [], firstFoodID: nil) == nil)
    }

    /// 栄養素への線が無い食材 (同梱のデータの卵) と、同梱のデータに無い食材は、道筋のある食材に数えない
    @Test func foodsWithoutNutrientsHaveNoPath() {
        #expect(foodIDsWithPath(foodIDs: ["food:mext-8-2023:12004", "food:mext-8-2023:06084", "f-removed"], master: .bundled) == ["food:mext-8-2023:06084"])
        #expect(foodIDsWithPath(foodIDs: ["food:mext-8-2023:12004"], master: .bundled).isEmpty)
    }

    /// 食材を選んでいる時は、食べたものの有無にかかわらずその食材
    @Test func foodSelectionIsKept() {
        #expect(shownConnectionSelection(selectedFoodID: "f2", tierFoodIDs: ["f0", "f1", "f2"], pathFoodIDs: [], firstFoodID: "f0") == .food("f2"))
        #expect(shownConnectionSelection(selectedFoodID: "f2", tierFoodIDs: ["f0", "f1", "f2"], pathFoodIDs: ["f1"], firstFoodID: "f0") == .food("f2"))
    }

    /// 選んだ食材が食材の段から外れた時 (見ている期間に食べていない、成分表から足した食材) は、選んでいない時と同じ起点
    @Test func foodSelectionOutsideTierFallsBack() {
        #expect(shownConnectionSelection(selectedFoodID: "f-generated", tierFoodIDs: ["f0", "f1"], pathFoodIDs: ["f1"], firstFoodID: "f0") == .collected)
        #expect(shownConnectionSelection(selectedFoodID: "f-generated", tierFoodIDs: ["f0"], pathFoodIDs: [], firstFoodID: "f0") == .food("f0"))
    }

    /// カードの 1 行は、期間の名前を付け、食べたものが無い・道筋のある食材が無い・道筋を光らせている・光らせていない で変わる
    @Test func collectedCardMessageTellsPeriodAndState() {
        #expect(collectedCardMessage(period: .today, eatenFoodCount: 0, pathFoodCount: 0, isSelected: false) == "今日食べたものを記録すると ここに菌が集まります")
        #expect(collectedCardMessage(period: .week, eatenFoodCount: 1, pathFoodCount: 0, isSelected: false) == "今週食べたものから集まった菌はまだいません")
        #expect(collectedCardMessage(period: .week, eatenFoodCount: 1, pathFoodCount: 1, isSelected: true) == "今週食べたものからの道筋が光っています")
        #expect(collectedCardMessage(period: .today, eatenFoodCount: 1, pathFoodCount: 1, isSelected: false) == "押すと 今日食べたものからの道筋が光ります")
    }

    /// 同じ記録でも、今日と今週で起点の食材と集めた菌の種類が変わる。今日は今日の食材だけ、今週は 6 日前までの食材を入れ、7 日前の食材はどちらにも入れない
    @Test func todayAndWeekUseOnlyTheirOwnMeals() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10)))
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        let natto = "food:mext-8-2023:04046"
        let burdock = "food:mext-8-2023:06084"
        let meals = [(0, natto), (-6, burdock), (-7, "food:mext-8-2023:06236")].map { daysAgo, foodID in
            MealRecord(eatenDateTime: calendar.date(byAdding: .day, value: daysAgo, to: now)!, foodID: foodID, grams: nil)
        }
        #expect(eatenFoodIDs(meals: meals, interval: BacteriaPeriod.today.interval(now: now, calendar: calendar), master: master) == [natto])
        #expect(eatenFoodIDs(meals: meals, interval: BacteriaPeriod.week.interval(now: now, calendar: calendar), master: master) == [natto, burdock])
        // 量なしの納豆は納豆菌とエクオールをつくる菌の 2 種類、ごぼうはほかの 7 種類に届く
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        /// 期間 `period` に集めた菌の種類の数
        func collectedKindCount(period: BacteriaPeriod) -> Int {
            bacteriumCountRows(
                collected: collectedBacteria(meals: meals, stools: [], interval: period.interval(now: now, calendar: calendar), master: master, tuning: tuning), master: master
            ).count
        }
        #expect(collectedKindCount(period: .today) == 2)
        #expect(collectedKindCount(period: .week) == 9)
    }
}
