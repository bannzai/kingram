import Foundation
import Testing

@testable import Kingram

/// 同梱のデータ (Master.json) のテスト。
struct MasterTests {
    /// 同梱の Master.json を読んだもの
    let master: Master

    /// 同梱の Master.json を読む。読めない時は投げ、全てのテストが失敗する
    init() throws {
        master = try loadBundledJSON(type: Master.self, resource: "Master")
    }

    /// 食材は 60 品目以上ある (issue #104 の完了条件)。
    @Test func hasAtLeastSixtyFoods() {
        #expect(master.foods.count >= 60)
    }

    /// 1 品ずつ選んで入れた食材が全て、成分表から作った食材より前に並ぶ (食材を選ぶ画面で先に出し、つながりの画面が先頭の食材 (ごぼう) を道筋の無い時に使うため。issue #122)。
    @Test func commonFoodsComeBeforeGeneratedFoods() {
        let firstGeneratedIndex = master.foods.firstIndex { !$0.isCommon } ?? master.foods.count
        #expect(master.foods[..<firstGeneratedIndex].allSatisfy { $0.isCommon })
        #expect(master.foods[firstGeneratedIndex...].allSatisfy { !$0.isCommon })
        // 68 品目に、菌が減る方向の食材として 5 品 (牛肉・豚肉・ベーコン・ハム・ウインナー。issue #123) と、食物繊維が 0 で成分表から作らない青魚 3 品 (さば・いわし・さんま。issue #171) を足した数
        #expect(firstGeneratedIndex == 76)
        #expect(master.foods.first?.id == "food:mext-8-2023:06084")
    }

    /// 成分表が調理の状態・皮の有無で分けた同じ食材の食品 (だいこん 根 皮つき ゆで: 06133) は食材の一覧に無く、その ID はだいこん (06134) として引ける。
    /// 部位が違う食品 (だいこん 葉: 06130) は、だいこんにまとめない。同梱のデータに無い ID は nil (owner の指示。`documents/DIRECTION.md` の 2026-12-20 の行)。
    @Test func mergedFoodIDResolvesToTheFoodItWasMergedInto() {
        #expect(!master.foods.contains { $0.id == "food:mext-8-2023:06133" })
        #expect(food(id: "food:mext-8-2023:06133", master: master)?.id == "food:mext-8-2023:06134")
        #expect(food(id: "food:mext-8-2023:06134", master: master)?.name == "だいこん")
        #expect(food(id: "food:mext-8-2023:06130", master: master)?.name == "だいこん 葉")
        #expect(food(id: "food:mext-8-2023:99999", master: master) == nil)
    }

    /// 前の版でまとめる前の食品 (だいこん 根 皮つき ゆで: 06133) を選んで保存した記録は、だいこん (06134) の記録と同じ食物繊維の量の表示と集めた菌になり、
    /// つながりの画面の食べた食材にもだいこんとして入る。腸内SNS の投稿の依頼にも、だいこんの名前で入る。
    @Test func recordOfMergedFoodIDCountsAsTheFoodItWasMergedInto() throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        let date = Date(timeIntervalSince1970: 0)
        let merged = MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06133", grams: 100)
        let representative = MealRecord(eatenDateTime: date, foodID: "food:mext-8-2023:06134", grams: 100)
        #expect(fiberGramsText(meal: merged, master: master) == fiberGramsText(meal: representative, master: master))
        #expect(fiberGramsText(meal: merged, master: master) != nil)
        #expect(collectedBacteria(meal: merged, master: master, tuning: tuning) == collectedBacteria(meal: representative, master: master, tuning: tuning))
        #expect(!collectedBacteria(meal: merged, master: master, tuning: tuning).isEmpty)
        #expect(eatenFoodIDs(meals: [merged], interval: DateInterval(start: date, duration: 1), master: master) == ["food:mext-8-2023:06134"])
        #expect(
            gutPostRequest(meals: [merged], walks: [], stools: [], interval: DateInterval(start: date, duration: 86_400), master: master, tuning: tuning)
                .meals.map(\.foodName) == ["だいこん"])
    }

    /// 同梱の Master.json を読む時間を、成分表から作った食材を足す前の形 (1 品ずつ選んだ食材だけ) と比べて記録する (issue #122 の「読み込みの時間が延びないか」)。
    /// 上限の 0.5 秒は、アプリが最初の画面を出すまでに読み終えてほしい長さとして置いた目安で、CI の実測 (PR 本文) より十分大きい
    @Test func decodingTimeIsRecorded() throws {
        let data = try Data(contentsOf: try #require(Bundle.main.url(forResource: "Master", withExtension: "json")))
        var commonOnly = try JSONDecoder().decode(Master.self, from: data)
        commonOnly.foods = commonOnly.foods.filter(\.isCommon)
        let commonOnlyData = try JSONEncoder().encode(commonOnly)
        /// `json` を 10 回読んだ 1 回あたりの秒数を返す
        func averageDecodingSeconds(json: Data) throws -> Double {
            let elapsed = try ContinuousClock().measure {
                for _ in 0..<10 {
                    _ = try JSONDecoder().decode(Master.self, from: json)
                }
            }
            return Double(elapsed.components.seconds) / 10 + Double(elapsed.components.attoseconds) / 1e19
        }
        let full = try averageDecodingSeconds(json: data)
        print("Master.json decoding: all \(master.foods.count) foods \(data.count) bytes \(full * 1000) ms, common \(commonOnly.foods.count) foods \(commonOnlyData.count) bytes \(try averageDecodingSeconds(json: commonOnlyData) * 1000) ms")
        #expect(full < 0.5)
    }

    /// 1.0 (9) までの版に入っていた 41 品目の ID が 1 つも欠けない (端末に保存した記録が ID で食材を指すため)。
    @Test(
        arguments: [
            "06084", "06153", "06223", "06007", "07107", "07148", "07054", "07124", "07006", "01004",
            "01006", "01170", "01088", "01085", "01032", "06263", "06061", "06214", "06267", "06032",
            "06317", "06136", "02007", "02003", "04051", "08039", "08001", "08028", "09041", "09051",
            "05001", "05018", "04046", "13025", "17045", "06236", "06068", "04032", "12004", "11219",
            "10134",
        ])
    func foodIDsOfReleasedBuildsAreKept(foodNumber: String) {
        #expect(master.foods.contains { $0.id == "food:mext-8-2023:\(foodNumber)" })
    }

    /// 菌が減る方向の食材 (DI-GM の良くない項目のうち赤身肉と加工肉。issue #123) が 1 品ずつ選んだ食材にあり、印を持たず、減る方向の線がユーバクテリウムとルミノコッカスを指す。
    /// 似ているが減る方向の線を持たない側: 鶏むね肉 (11219) は赤身肉・加工肉に当たらない。
    @Test(arguments: ["11051", "11134", "11183", "11176", "11186"])
    func decreaseFoodsAreCommonAndPointToBacteria(foodNumber: String) throws {
        let food = try #require(master.foods.first { $0.id == "food:mext-8-2023:\(foodNumber)" })
        #expect(food.isCommon)
        #expect(food.role == nil)
        #expect(food.decreasedBacteriumIDs == ["bacterium:genus:eubacterium", "bacterium:genus:ruminococcus"])
        #expect(Set(food.decreasedBacteriumIDs ?? []).isSubset(of: Set(master.bacteria.map(\.id))))
        #expect(master.foods.first { $0.id == "food:mext-8-2023:11219" }?.decreasedBacteriumIDs == nil)
    }

    /// 食材を選ぶ画面に出す食材 (`isPickable`) は 100 品目以上 250 品目以下 (issue #169 の完了条件。issue に書いた幅で、ふだん食べて菌との関係を出典つきで説明できる食材だけに絞る)。
    @Test func pickerFoodsAreBetweenOneHundredAndTwoHundredFifty() {
        #expect((100...250).contains(master.foods.filter(\.isPickable).count))
    }

    /// 食材を選ぶ画面に出す食材のどれもが、栄養素への線か菌が減る方向の線を 1 本以上持つ (issue #169。菌が減る方向の線だけを持つ牛肉などを残すのは、
    /// 起票元の答え https://github.com/bannzai/kingram/issues/169#issuecomment-7881868899 による)。似ているが画面に出さない側: 線の無い卵 (12004) は出さない。
    @Test func everyPickerFoodHasSomeLine() throws {
        #expect(master.foods.filter(\.isPickable).filter { $0.nutrientIDs.isEmpty && ($0.decreasedBacteriumIDs ?? []).isEmpty }.map(\.name) == [])
        let egg = try #require(master.foods.first { $0.id == "food:mext-8-2023:12004" })
        #expect(egg.nutrientIDs.isEmpty && egg.decreasedBacteriumIDs == nil)
        #expect(!egg.isPickable)
    }

    /// 食材を選ぶ画面に出す食材を、線の先の菌の組 (増える方向の菌の集まりと減る方向の菌の集まり) で分けた時、最も多い組の食材が半分以下 (issue #169 の完了条件。
    /// 前は成分表から作った 722 品目のうち 444 品目が同じ組だった)。
    @Test func noBacteriaSetCoversMoreThanHalfOfPickerFoods() throws {
        let bacteriumIDsByNutrientID = Dictionary(uniqueKeysWithValues: master.nutrients.map { ($0.id, Set($0.bacteriumIDs)) })
        let pickerFoods = master.foods.filter(\.isPickable)
        #expect(
            try #require(
                Dictionary(grouping: pickerFoods) { food in
                    [food.nutrientIDs.reduce(into: Set<Bacterium.ID>()) { $0.formUnion(bacteriumIDsByNutrientID[$1] ?? []) }, Set(food.decreasedBacteriumIDs ?? [])]
                }.values.map(\.count).max()) * 2 <= pickerFoods.count)
    }

    /// 菌は 16 種類で、issue #171 で足した 7 種類 (アナエロスティペス・プレボテラ・エクオールをつくる菌・海苔を分解する菌・ゴルドニバクター・サーモフィルス菌・ロゼブリア) がある。
    @Test func hasSixteenBacteriaIncludingTheOnesAddedInIssue171() {
        #expect(master.bacteria.count == 16)
        #expect(
            Set(
                [
                    "bacterium:genus:anaerostipes", "bacterium:species:prevotella-copri", "bacterium:species:slackia-isoflavoniconvertens",
                    "bacterium:species:phocaeicola-plebeius", "bacterium:genus:gordonibacter", "bacterium:species:streptococcus-thermophilus", "bacterium:genus:roseburia",
                ]
            ).isSubset(of: Set(master.bacteria.map(\.id))))
    }

    /// 栄養素に、アラビノキシラン・イソフラボン・ポルフィラン・エラジタンニン・オメガ3 脂肪酸と、ヨーグルトの生きた菌 (生きたサーモフィルス菌) がある (issue #171 の完了条件)。
    @Test func hasTheNutrientsAddedInIssue171() {
        let namesByID = Dictionary(uniqueKeysWithValues: master.nutrients.map { ($0.id, $0.name) })
        #expect(namesByID["nutrient:kingram:arabinoxylan"] == "アラビノキシラン")
        #expect(namesByID["nutrient:kingram:isoflavone"] == "イソフラボン")
        #expect(namesByID["nutrient:kingram:porphyran"] == "ポルフィラン")
        #expect(namesByID["nutrient:kingram:ellagitannin"] == "エラジタンニン")
        #expect(namesByID["nutrient:kingram:omega-3-fatty-acid"] == "オメガ3 脂肪酸")
        #expect(namesByID["nutrient:kingram:live-streptococcus-thermophilus"] == "生きたサーモフィルス菌")
    }

    /// 食材を選ぶ画面に出る 豆腐・納豆・海苔・小麦全粒粉・くるみ・ヨーグルト・さば を食べた記録 (量あり・量なし) で、それぞれ issue #171 で足した菌が集まる。
    /// さば・いわし・さんま・鮭も食材を選ぶ画面に出る (issue #171 の完了条件)。期待する菌は issue の表の組で、集めた菌の計算 (`collectedBacteria`) を通して確かめる
    @Test(
        arguments: [
            ("04032", "bacterium:species:slackia-isoflavoniconvertens"),
            ("04046", "bacterium:species:slackia-isoflavoniconvertens"),
            ("09003", "bacterium:species:phocaeicola-plebeius"),
            ("01023", "bacterium:species:prevotella-copri"),
            ("05014", "bacterium:genus:gordonibacter"),
            ("13025", "bacterium:species:streptococcus-thermophilus"),
            ("10154", "bacterium:genus:roseburia"),
            ("10047", "bacterium:genus:roseburia"),
            ("10173", "bacterium:genus:roseburia"),
            ("10134", "bacterium:genus:roseburia"),
        ])
    func pickerFoodsCollectTheBacteriaAddedInIssue171(foodNumber: String, bacteriumID: Bacterium.ID) throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        let food = try #require(master.foods.first { $0.id == "food:mext-8-2023:\(foodNumber)" })
        #expect(food.isPickable)
        let date = Date(timeIntervalSince1970: 0)
        #expect(
            (collectedBacteria(meal: MealRecord(eatenDateTime: date, foodID: food.id, grams: 100), master: master, tuning: tuning)[bacteriumID] ?? 0) > 0,
            "\(food.name) 100 g で \(bacteriumID) が集まらない")
        #expect(
            (collectedBacteria(meal: MealRecord(eatenDateTime: date, foodID: food.id, grams: nil), master: master, tuning: tuning)[bacteriumID] ?? 0) > 0,
            "\(food.name) の量の無い記録で \(bacteriumID) が集まらない")
    }

    /// 食材を選ぶ画面に出す食材を、線の先の菌の組 (増える方向の菌の集まりと減る方向の菌の集まり) で分けた種類の数が、PR #170 の時の 13 より多い (issue #171 の完了条件)。
    @Test func pickerFoodsHaveMoreBacteriaSetsThanThirteen() {
        let bacteriumIDsByNutrientID = Dictionary(uniqueKeysWithValues: master.nutrients.map { ($0.id, Set($0.bacteriumIDs)) })
        #expect(
            Set(
                master.foods.filter(\.isPickable).map { food in
                    [food.nutrientIDs.reduce(into: Set<Bacterium.ID>()) { $0.formUnion(bacteriumIDsByNutrientID[$1] ?? []) }, Set(food.decreasedBacteriumIDs ?? [])]
                }
            ).count > 13)
    }

    /// 前の版でまとめる前に配った 1,366 品目の ID (`tools/mext-foods/test/fixtures/food-ids-before-merging.json` の全件) のどれを指す記録も、食材を選ぶ画面に出す・出さないに
    /// かかわらず、名前と食物繊維の量を持って表示され、まとめた先の食材を選んだ記録と同じ菌を集める (issue #169。食材を選ぶ画面に出さないだけで、データと ID は消さない)。
    /// 線の無い食材 (あおさ等) は菌を集めないのが正しいため、集めた菌が空でないことは確かめない
    @Test func recordsOfEveryReleasedFoodIDAreShown() throws {
        let tuning = try loadBundledJSON(type: Tuning.self, resource: "Tuning")
        // テストのファイルの場所からリポジトリの直下を求め、Python のテストと同じ一覧のファイルを読む (同じ一覧を 2 か所に置かないため)
        let releasedFoodIDs = try JSONDecoder().decode(
            [Food.ID].self,
            from: Data(
                contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .appendingPathComponent("tools/mext-foods/test/fixtures/food-ids-before-merging.json")))
        #expect(releasedFoodIDs.count == 1366)
        let date = Date(timeIntervalSince1970: 0)
        for releasedFoodID in releasedFoodIDs {
            let resolved = try #require(food(id: releasedFoodID, master: master), "\(releasedFoodID) が食材として引けない")
            let meal = MealRecord(eatenDateTime: date, foodID: releasedFoodID, grams: 100)
            #expect(!resolved.name.isEmpty)
            #expect(fiberGramsText(meal: meal, master: master) != nil, "\(releasedFoodID) の食物繊維の量が出ない")
            // 期待する菌は collectedBacteria を通さず、食材の栄養素への線から求める (画面に出さない食材で空を返すように壊れても落ちるように)
            #expect(
                Set(collectedBacteria(meal: meal, master: master, tuning: tuning).keys)
                    == (resolved.role == nil
                        ? Set<Bacterium.ID>()
                        : Set(master.nutrients.filter { resolved.nutrientIDs.contains($0.id) }.flatMap(\.bacteriumIDs))),
                "\(releasedFoodID) の集めた菌が違う")
        }
        #expect(releasedFoodIDs.contains { food(id: $0, master: master)?.isPickable == false })
        // 画面に出さない食材 (りんご ジャム) の記録も菌を集める
        let jam = try #require(food(id: "food:mext-8-2023:07154", master: master))
        #expect(!jam.isPickable)
        #expect(!collectedBacteria(meal: MealRecord(eatenDateTime: date, foodID: jam.id, grams: 100), master: master, tuning: tuning).isEmpty)
    }

    /// 表示名が重なる食材が無い (食材を選ぶ画面で見分けられなくなるため)。
    @Test func foodNamesAreUnique() {
        #expect(Set(master.foods.map(\.name)).count == master.foods.count)
    }

    /// 食材が成分表の食物繊維の種類ごとの量を持つ (押麦 01006: 水溶性 4.3 g・不溶性 3.6 g・難消化性でん粉 0.4 g)。表に無い食材 (ひじき 09051) は nil。
    @Test func foodsHaveFiberTypeGramsFromTheFoodCompositionTable() throws {
        let barley = try #require(master.foods.first { $0.id == "food:mext-8-2023:01006" })
        #expect(barley.solubleFiberGramsPer100g == 4.3 && barley.insolubleFiberGramsPer100g == 3.6 && barley.resistantStarchGramsPer100g == 0.4)
        let hijiki = try #require(master.foods.first { $0.id == "food:mext-8-2023:09051" })
        #expect(hijiki.solubleFiberGramsPer100g == nil && hijiki.insolubleFiberGramsPer100g == nil)
    }

    /// 2026-12-13 に足した食材が、成分表の値と線で入っている (食パン 01026: 食物繊維総量 4.2 g、難消化性でん粉 1.1 g が総量の 1 割以上、不溶性食物繊維 1.9 g が水溶性 0.4 g 以上)。
    @Test func breadHasTheValueAndLinksFromTheFoodCompositionTable() throws {
        let bread = try #require(master.foods.first { $0.id == "food:mext-8-2023:01026" })
        #expect(bread.fiberGramsPer100g == 4.2)
        #expect(bread.nutrientIDs == ["nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber"])
    }

    /// どの ID も `<種類>:<番号や名前の体系>:<体系の中の番号や名前>` の形で、種類と体系はデータの形のページの表のとおり。
    @Test func everyIDHasTheDocumentedShape() throws {
        for (ids, pattern) in [
            (master.foods.map(\.id), #"^food:mext-8-2023:[0-9]{5}$"#),
            (master.nutrients.map(\.id), #"^nutrient:kingram:[a-z0-9]+(-[a-z0-9]+)*$"#),
            (master.bacteria.map(\.id), #"^bacterium:(genus|species):[a-z0-9]+(-[a-z0-9]+)*$"#),
            (master.metabolites.map(\.id), #"^metabolite:kingram:[a-z0-9]+(-[a-z0-9]+)*$"#),
            (master.effects.map(\.id), #"^effect:kingram:[a-z0-9]+(-[a-z0-9]+)*$"#),
        ] {
            let regex = try Regex(pattern)
            for id in ids {
                #expect(id.wholeMatch(of: regex) != nil, "\(id) が \(pattern) の形でない")
            }
        }
    }

    /// 種の ID は、属名と種小名をハイフンでつないだ形にする (例: bacterium:species:bacillus-subtilis)。
    @Test func speciesIDsJoinGenusAndSpecies() {
        for id in master.bacteria.map(\.id) where id.hasPrefix("bacterium:species:") {
            #expect(id.split(separator: ":")[2].contains("-"), "\(id) に種小名が無い")
        }
    }

    /// 同じ種類の中で ID が重ならない。
    @Test func idsAreUnique() {
        for ids in [master.foods.map(\.id), master.nutrients.map(\.id), master.bacteria.map(\.id), master.metabolites.map(\.id), master.effects.map(\.id)] {
            #expect(Set(ids).count == ids.count)
        }
    }

    /// 全ての線 (ID の参照) が、実在する次の段の ID を指す。
    @Test func everyLinkPointsToAnExistingID() {
        let nutrientIDs = Set(master.nutrients.map(\.id))
        let bacteriumIDs = Set(master.bacteria.map(\.id))
        let metaboliteIDs = Set(master.metabolites.map(\.id))
        let effectIDs = Set(master.effects.map(\.id))
        for food in master.foods {
            for id in food.nutrientIDs {
                #expect(nutrientIDs.contains(id), "\(food.id) の線 \(id) が無い")
            }
        }
        for nutrient in master.nutrients {
            for id in nutrient.bacteriumIDs {
                #expect(bacteriumIDs.contains(id), "\(nutrient.id) の線 \(id) が無い")
            }
        }
        for bacterium in master.bacteria {
            for id in bacterium.metaboliteIDs {
                #expect(metaboliteIDs.contains(id), "\(bacterium.id) の線 \(id) が無い")
            }
        }
        for metabolite in master.metabolites {
            for id in metabolite.effectIDs {
                #expect(effectIDs.contains(id), "\(metabolite.id) の線 \(id) が無い")
            }
        }
    }

    /// 育菌・補菌の印が付いた食材は、菌までたどれる線を持つ (印が付いているのに菌が集まらない食材を作らない)。
    @Test func foodsWithARoleReachSomeBacteria() {
        for food in master.foods where food.role != nil {
            #expect(!reachableBacteriumIDs(food: food, master: master).isEmpty, "\(food.id) から菌にたどれない")
        }
    }

    /// 健康への作用は 10 領域。
    @Test func tenEffects() {
        #expect(master.effects.count == 10)
    }

    /// どの領域にも、代謝物からの線が 1 本以上ある (関わる菌が数えられない領域を作らない)。
    @Test func everyEffectHasAnIncomingLink() {
        let linked = Set(master.metabolites.flatMap(\.effectIDs))
        for effect in master.effects {
            #expect(linked.contains(effect.id), "\(effect.id) に代謝物からの線が無い")
        }
    }

    /// 健康への作用の説明文は、改善・抑制・予防の断定を使わない (`documents/PROJECT.md` の「表現の制約」)。
    @Test func effectSummariesAvoidAssertiveWords() {
        for effect in master.effects {
            for word in ["改善", "抑制", "予防", "治る", "治す", "効く", "効果"] {
                #expect(!effect.summary.contains(word), "\(effect.id) の説明文に「\(word)」がある")
            }
        }
    }

    /// 見本で値を挙げていた食材が、成分表の値で入っている (ごぼう 根 生: 食品番号 06084、食物繊維総量 5.7 g)。
    @Test func burdockHasTheValueFromTheFoodCompositionTable() throws {
        let burdock = try #require(master.foods.first { $0.id == "food:mext-8-2023:06084" })
        #expect(burdock.fiberGramsPer100g == 5.7)
        #expect(burdock.role == .grow)
    }

    /// 量の目安は、資料で確かめた 13 品目だけが持つ (確かめられない食材には目安を出さない。issue #89)。
    /// 1 つ分の重さは 0 g より大きく、廃棄率は 0 % 以上 100 % 未満で、数え方は空でない。
    @Test func amountGuidesAreOnlyOnCheckedFoodsAndInRange() {
        #expect(
            Set(master.foods.filter { $0.amountGuide != nil }.map(\.id))
                == Set(
                    ["06084", "06153", "06223", "06007", "06214", "06263", "06267", "06317", "08001", "08028", "04032", "01088", "11219"].map { "food:mext-8-2023:\($0)" }))
        for food in master.foods {
            guard let guide = food.amountGuide else { continue }
            #expect(guide.grossGrams > 0, "\(food.id) の 1 つ分の重さが 0 g 以下")
            #expect((0..<100).contains(guide.refusePercent), "\(food.id) の廃棄率が 0 % 以上 100 % 未満でない")
            #expect(!guide.unit.trimmingCharacters(in: .whitespaces).isEmpty, "\(food.id) の数え方が空")
        }
    }

    /// ごぼうの目安は、出どころの表の 1 本 180 g と、成分表の ごぼう 根 生 (06084) の廃棄率 10 % で入っている。
    @Test func burdockAmountGuideHasTheValuesFromTheSources() throws {
        let guide = try #require(master.foods.first { $0.id == "food:mext-8-2023:06084" }?.amountGuide)
        #expect(guide.unit == "1 本")
        #expect(guide.grossGrams == 180)
        #expect(guide.refusePercent == 10)
    }
}
