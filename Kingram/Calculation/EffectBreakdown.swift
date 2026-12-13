/// 健康への作用の領域 `effect` に関わる菌を、集めた数 (匹) と並べて、同梱のデータの菌の順に返す。関わる菌は、菌 → 代謝物 → 健康への作用 の線で領域に届く菌の全部で、集めていない菌は 0 匹とする。
///
/// 同じ菌が複数の代謝物で同じ領域につながっていても 1 回だけ返す。`collected` は `collectedBacteria(meals:stools:interval:master:tuning:)` の結果で、同梱のデータに無い菌は数えない。
/// 数は菌ごとに四捨五入した整数にする。画面の領域の数をこの並びの和にして、内訳の合計と領域の数を一致させるため (菌の画面の合計と同じ数え方)。
func effectBacteriumCounts(effect: Effect, collected: [Bacterium.ID: Double], master: Master) -> [(bacterium: Bacterium, count: Int)] {
    master.bacteria
        .filter { bacterium in master.metabolites.contains { bacterium.metaboliteIDs.contains($0.id) && $0.effectIDs.contains(effect.id) } }
        .map { ($0, Int((collected[$0.id] ?? 0).rounded())) }
}

/// 食べた食材 `eatenFoodIDs` のうち、食材 → 栄養素 → 腸内細菌 の線で菌 `bacterium` につながるものを、同梱のデータの食材の順に返す。
func eatenFoodsLinkedToBacterium(bacterium: Bacterium, eatenFoodIDs: Set<Food.ID>, master: Master) -> [Food] {
    master.foods.filter { eatenFoodIDs.contains($0.id) && reachableBacteriumIDs(food: $0, master: master).contains(bacterium.id) }
}
