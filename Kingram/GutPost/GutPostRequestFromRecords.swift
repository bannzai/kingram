import Foundation

/// その日の記録から、AI に投稿を作ってもらう依頼 (`GutPostRequest`) を作る。
/// 送るのは、その日の食べたもの (食材の名前と量)・歩いた分数の合計・お通じがあった時の旅立った菌の数だけで、お通じの形と実感は入れない (owner の決定。issue #21)。
/// 依頼に入れるのはその日 (`interval`) の記録だけで、それより前の記録を渡しても数は変わらない (旅立った菌の数は `collectedBacteria(meals:stools:interval:master:tuning:)` が期間の中の記録だけで求める)。
/// 同梱のデータに無い食材の記録は入れない。
func gutPostRequest(
    meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning
) -> GutPostRequest {
    GutPostRequest(
        meals: requestMeals(meals: meals, interval: interval, master: master),
        walkMinutes: totalWalkMinutes(walks: walks, interval: interval),
        stool: requestStool(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning))
}

/// その日の食べたものを、食べた順に、食材の名前と量にして返す。同梱のデータに無い食材の記録は入れない
private func requestMeals(meals: [MealRecord], interval: DateInterval, master: Master) -> [GutPostRequest.Meal] {
    meals
        .filter { (meal: MealRecord) -> Bool in isWithinDay(dateTime: meal.eatenDateTime, interval: interval) }
        .sorted { (left: MealRecord, right: MealRecord) -> Bool in left.eatenDateTime < right.eatenDateTime }
        .compactMap { (meal: MealRecord) -> GutPostRequest.Meal? in
            master.foods.first { $0.id == meal.foodID }.map { (food: Food) -> GutPostRequest.Meal in GutPostRequest.Meal(foodName: food.name, grams: meal.grams) }
        }
}

/// その日に歩いた分数の合計を返す
private func totalWalkMinutes(walks: [WalkRecord], interval: DateInterval) -> Int {
    walks.filter { (walk: WalkRecord) -> Bool in isWithinDay(dateTime: walk.walkedDateTime, interval: interval) }.map(\.minutes).reduce(0, +)
}

/// その日にお通じがあれば旅立った菌の数を、無ければ nil を返す
private func requestStool(meals: [MealRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning) -> GutPostRequest.Stool? {
    guard hasStool(stools: stools, interval: interval) else { return nil }
    return GutPostRequest.Stool(departedCount: departedBacteriaCount(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning))
}

/// `dateTime` が `interval` の中 (始まりを含み、終わりを含まない) にあるかを返す
private func isWithinDay(dateTime: Date, interval: DateInterval) -> Bool {
    interval.start <= dateTime && dateTime < interval.end
}
