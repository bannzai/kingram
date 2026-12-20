import Foundation

/// 食べたもの 1 件で集まる菌の数 (匹) を、菌ごとに返す。
///
/// 集まる数の合計は、育菌の食材なら食物繊維の量 × 調整値の「食物繊維 1 g あたりに集まる菌の数」、
/// 食物繊維の無い育菌の食材 (オメガ3 脂肪酸の線がある魚) なら食べた量 (10 g 単位) × 調整値の「食物繊維の無い育菌の食材 10 g あたりに集まる菌の数」、
/// 補菌の食材なら食べた量 (10 g 単位) × 調整値の「補菌の食材 10 g あたりに集まる菌の数」。印の無い食材では集まらない。
/// 合計を、食材 → 栄養素 → 腸内細菌 の線でたどれる菌に等分する。
/// 量を入れずに記録した食べたもの (`meal.grams` が nil) は、食材の印によらず、たどれる菌のそれぞれに `tuning.bacteriaPerBacteriumOfMealWithoutGrams` 匹を足す。
/// 「匹」は記録から決める見せ方上の数で、端数を持つ。整数にするのは画面に出す時。
func collectedBacteria(meal: MealRecord, master: Master, tuning: Tuning) -> [Bacterium.ID: Double] {
    guard let food = food(id: meal.foodID, master: master), let role = food.role else {
        return [:]
    }
    let bacteriumIDs = reachableBacteriumIDs(food: food, master: master)
    guard !bacteriumIDs.isEmpty else {
        return [:]
    }
    guard let grams = meal.grams else {
        return Dictionary(uniqueKeysWithValues: bacteriumIDs.map { ($0, tuning.bacteriaPerBacteriumOfMealWithoutGrams) })
    }
    let total: Double
    switch role {
    case .grow where food.fiberGramsPer100g > 0:
        total = fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: grams) * tuning.bacteriaPerFiberGram
    case .grow:
        // 10: 調整値の単位 (食物繊維の無い育菌の食材 10 g あたり) に合わせるための換算で、調整する数ではない
        total = grams / 10 * tuning.bacteriaPerTenGramsOfGrowFoodWithoutFiber
    case .add:
        // 10: 調整値の単位 (補菌の食材 10 g あたり) に合わせるための換算で、調整する数ではない
        total = grams / 10 * tuning.bacteriaPerTenGramsOfAddFood
    }
    return Dictionary(uniqueKeysWithValues: bacteriumIDs.map { ($0, total / Double(bacteriumIDs.count)) })
}

/// 食材から 食材 → 栄養素 → 腸内細菌 の線でたどれる菌の ID を、重複なく線の順に返す。
func reachableBacteriumIDs(food: Food, master: Master) -> [Bacterium.ID] {
    var result: [Bacterium.ID] = []
    for nutrientID in food.nutrientIDs {
        guard let nutrient = master.nutrients.first(where: { $0.id == nutrientID }) else {
            continue
        }
        for bacteriumID in nutrient.bacteriumIDs where !result.contains(bacteriumID) {
            result.append(bacteriumID)
        }
    }
    return result
}

/// 期間 (`interval.start` 以上 `interval.end` 未満) に集めた菌の数 (匹) を、菌ごとに返す。
///
/// 期間の記録を時刻の順にたどり、食べたものでは `collectedBacteria(meal:master:tuning:)` の数を足し、
/// うんちでは、その時点で集めた数のうち調整値の「うんち 1 回で旅立つ菌の割合」を引く (旅立ち)。
/// 同じ時刻の食べたものとうんちは、食べたものを先に数える。
func collectedBacteria(meals: [MealRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning) -> [Bacterium.ID: Double] {
    /// `date` が期間 (`interval.start` 以上 `interval.end` 未満) に入るかを返す。
    func isInInterval(date: Date) -> Bool {
        interval.start <= date && date < interval.end
    }
    let mealsInInterval = meals.filter { isInInterval(date: $0.eatenDateTime) }.sorted { $0.eatenDateTime < $1.eatenDateTime }

    var counts: [Bacterium.ID: Double] = [:]
    var mealIndex = 0
    /// まだ数えていない期間の食べたもののうち、`lastEatenDateTime` 以前に食べたものを `counts` に足し、`mealIndex` を進める。
    func addMeals(lastEatenDateTime: Date) {
        while mealIndex < mealsInInterval.count, mealsInInterval[mealIndex].eatenDateTime <= lastEatenDateTime {
            counts.merge(collectedBacteria(meal: mealsInInterval[mealIndex], master: master, tuning: tuning), uniquingKeysWith: +)
            mealIndex += 1
        }
    }
    for stoolTime in stools.map(\.passedDateTime).filter(isInInterval).sorted() {
        addMeals(lastEatenDateTime: stoolTime)
        counts = counts.mapValues { $0 * (1 - tuning.stoolDepartureRatio) }
    }
    addMeals(lastEatenDateTime: .distantFuture)
    return counts
}
