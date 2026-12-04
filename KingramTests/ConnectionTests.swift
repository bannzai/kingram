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
            Food(id: "f1", name: "食材 1", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n1", "n2"]),
            Food(id: "f2", name: "食材 2", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n3"]),
            Food(id: "f3", name: "食材 3", fiberGramsPer100g: 1, role: .grow, nutrientIDs: ["n-removed"]),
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
            Effect(id: "e1", name: "作用 1", summary: "", isUnderStudy: false),
            Effect(id: "e2", name: "作用 2", summary: "", isUnderStudy: false),
            Effect(id: "e3", name: "作用 3", summary: "", isUnderStudy: true),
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
        #expect(reachableConnectionNodeIDs(foodID: "f1", master: master) == ["f1", "n1", "n2", "b1", "b2", "m1", "e1"])
    }

    /// 食材 2 を選ぶと、別の栄養素を通って食材 1 の道筋の一部 (b1 → m1 → e1) にも届く。
    @Test func pathMergesIntoSharedBacterium() {
        #expect(reachableConnectionNodeIDs(foodID: "f2", master: master) == ["f2", "n3", "b3", "b1", "m2", "m1", "e2", "e1"])
    }

    /// 無い栄養素を指す線しか持たない食材を選ぶと、食材自身と線の先の ID のほかは光らない (描く側は無い ID の要素と線を描かない)。
    @Test func foodWithMissingNutrientLightsNothingElse() {
        #expect(reachableConnectionNodeIDs(foodID: "f3", master: master) == ["f3", "n-removed"])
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
                reachableConnectionNodeIDs(foodID: food.id, master: master)
                    == Set([food.id]).union(nutrientIDs).union(bacteriumIDs).union(metaboliteIDs)
                    .union(master.metabolites.filter { metaboliteIDs.contains($0.id) }.flatMap(\.effectIDs)),
                "\(food.name) の光る道筋が線をたどった結果と違う"
            )
        }
    }

    /// 同梱のデータのごぼうを選ぶと、イヌリンと不溶性食物繊維を通る道筋が光り、ごぼうの線が届かない補菌の栄養素 (生きた乳酸菌) は光らない。
    @Test func bundledBurdockLightsInulinButNotLiveLactobacillus() throws {
        let lit = reachableConnectionNodeIDs(foodID: "food:mext-8-2023:06084", master: try loadBundledJSON(type: Master.self, resource: "Master"))
        #expect(lit.contains("nutrient:kingram:inulin"))
        #expect(lit.contains("nutrient:kingram:insoluble-fiber"))
        #expect(!lit.contains("nutrient:kingram:live-lactic-acid-bacteria"))
        #expect(!lit.contains(where: { $0.hasPrefix("food:") && $0 != "food:mext-8-2023:06084" }))
    }

    /// 描く線は、選んでいる食材 1 から出る線と、食材でない段から出る線の全て。選んでいない食材 2・3 から出る線は描かない。
    @Test func drawnLinesKeepOnlyShownFoodAmongFoods() {
        #expect(
            drawnConnectionLines(master: master, shownFoodID: "f1").map { "\($0.from)>\($0.to)" } == [
                "f1>n1", "f1>n2",
                "n1>b1", "n2>b2", "n3>b3", "n3>b1",
                "b1>m1", "b3>m2", "b4>m3",
                "m1>e1", "m2>e2", "m3>e3",
            ])
    }

    /// 選んでいる食材が無い時は、食材の段から出る線を 1 本も描かない。
    @Test func drawnLinesWithoutShownFoodHaveNoFoodLines() {
        #expect(!drawnConnectionLines(master: master, shownFoodID: nil).contains { $0.from.hasPrefix("f") })
        #expect(drawnConnectionLines(master: master, shownFoodID: nil).count == 10)
    }

    /// 描く順は、光らない線を先に、光る線を後に並べ、それぞれの中は描く線の順のまま。光るのは光る要素 (食材 1 から届く要素) から出る線だけ。
    @Test func drawingOrderPutsLitLinesLastKeepingOrder() {
        #expect(
            connectionLinesInDrawingOrder(
                master: master,
                shownFoodID: "f1",
                litNodeIDs: reachableConnectionNodeIDs(foodID: "f1", master: master)
            ).map { "\($0.from)>\($0.to):\($0.isLit)" } == [
                "n3>b3:false", "n3>b1:false", "b3>m2:false", "b4>m3:false", "m2>e2:false", "m3>e3:false",
                "f1>n1:true", "f1>n2:true", "n1>b1:true", "n2>b2:true", "b1>m1:true", "m1>e1:true",
            ])
    }

    /// 光る要素が無い時は、全ての線が光らない線として描く線の順に並ぶ。
    @Test func drawingOrderWithNothingLitKeepsAllLinesDimmed() {
        let order = connectionLinesInDrawingOrder(master: master, shownFoodID: nil, litNodeIDs: [])
        #expect(order.allSatisfy { !$0.isLit })
        #expect(order.map { "\($0.from)>\($0.to)" } == drawnConnectionLines(master: master, shownFoodID: nil).map { "\($0.from)>\($0.to)" })
    }
}
