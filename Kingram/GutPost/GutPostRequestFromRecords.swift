import Foundation

/// その日の記録から、AI に投稿を作ってもらう依頼 (`GutPostRequest`) を作る。
/// 送るのは、その日の食べたもの (食材の名前と量)・歩いた分数の合計・お通じがあった時の旅立った菌の数だけで、お通じの形と実感は入れない (owner の決定。issue #21)。
/// 依頼に入れるのはその日 (`interval`) の記録だけで、それより前の記録を渡しても数は変わらない (旅立った菌の数は `collectedBacteria(meals:stools:interval:master:tuning:)` が期間の中の記録だけで求める)。
/// 同梱のデータに無い食材の記録は入れない。食べたものは食べた順に先頭から `gutPostRequestMealsLimit` 件まで、歩いた分数の合計は `walkMinutesUpperBound` 分までにする
/// (記録の画面は 1 日の件数と合計を制限しないが、Functions は上限を超えた依頼を断り、その日は AI の投稿を作れなくなるため)。
func gutPostRequest(
    meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning
) -> GutPostRequest {
    GutPostRequest(
        meals: requestMeals(meals: meals, interval: interval, master: master),
        walkMinutes: totalWalkMinutes(walks: walks, interval: interval),
        stool: requestStool(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning))
}

/// 腸内SNS の画面を開いた時と記録の後の先読みが、`day` の記録から AI に頼む依頼を作る。
/// 2 つが同じ記録から同じ依頼を作るため (同じ依頼の受け取りは `GutSNSTimeline.load(source:request:requestDay:isPulled:)` で 1 回にまとまる)、作り方をこの関数だけに置く。
/// 同梱のデータを読めていない時 (`master` が nil) は、記録の画面と同じ同梱のデータ (`recordScreenMaster`) を使う
func gutSNSPostRequest(
    meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], day: DateInterval, master: Master?, tuning: Tuning
) -> GutPostRequest {
    gutPostRequest(meals: meals, walks: walks, stools: stools, interval: day, master: master ?? recordScreenMaster, tuning: tuning)
}

/// AI の投稿の依頼に入れる食べたものの数の上限。30: Functions が受け付ける上限 (`functions/src/gut_posts.ts` の GUT_POST_REQUEST_LIMITS.meals) と同じ数
let gutPostRequestMealsLimit = 30

/// その日の食べたものを、食べた順に、食材の名前と量にして、先頭から `gutPostRequestMealsLimit` 件まで返す。同梱のデータに無い食材の記録は入れない
private func requestMeals(meals: [MealRecord], interval: DateInterval, master: Master) -> [GutPostRequest.Meal] {
    Array(
        meals
            .filter { (meal: MealRecord) -> Bool in isWithinDay(dateTime: meal.eatenDateTime, interval: interval) }
            .sorted { (left: MealRecord, right: MealRecord) -> Bool in left.eatenDateTime < right.eatenDateTime }
            .compactMap { (meal: MealRecord) -> GutPostRequest.Meal? in
                master.foods.first { $0.id == meal.foodID }.map { (food: Food) -> GutPostRequest.Meal in GutPostRequest.Meal(foodName: food.name, grams: meal.grams) }
            }
            .prefix(gutPostRequestMealsLimit))
}

/// その日に歩いた分数の合計を、`walkMinutesUpperBound` 分までにして返す
private func totalWalkMinutes(walks: [WalkRecord], interval: DateInterval) -> Int {
    min(walks.filter { (walk: WalkRecord) -> Bool in isWithinDay(dateTime: walk.walkedDateTime, interval: interval) }.map(\.minutes).reduce(0, +), walkMinutesUpperBound)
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
