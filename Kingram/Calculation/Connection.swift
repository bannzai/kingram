import Foundation

/// つながりの 5 段 (食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用) の線を、上の段から順に、段の中は同梱のデータの並びの順で返す。
/// `from` は上の段の ID、`to` は次の段の ID。ID は種類ごとに接頭辞が違い (`food:`・`nutrient:` 等)、段をまたいで重ならない。
/// 同梱のデータに無い ID を指す線もそのまま返す (描く側は、描く先の無い線を描かない)。
func connectionLines(master: Master) -> [(from: String, to: String)] {
    // 段ごとに (上の段の ID, 線の先の ID の並び) を並べる。flatMap を + でつなぐ 1 つの式では型の推論が終わらないため、型を書いた配列にしている
    ([
        master.foods.map { (from: $0.id, toIDs: $0.nutrientIDs) },
        master.nutrients.map { (from: $0.id, toIDs: $0.bacteriumIDs) },
        master.bacteria.map { (from: $0.id, toIDs: $0.metaboliteIDs) },
        master.metabolites.map { (from: $0.id, toIDs: $0.effectIDs) },
    ] as [[(from: String, toIDs: [String])]])
    .joined()
    .flatMap { link in link.toIDs.map { (from: link.from, to: $0) } }
}

/// 食材 `foodIDs` のどれかから `connectionLines(master:)` の線を下の段へたどって届く ID を、食材自身を含めて返す。
/// つながりの画面で光らせる段の要素で、線は `from` がこの集合に入るものが光る。食材を 1 つ選んだ時は 1 つだけを、集めた菌からたどる時は見ている期間に食べた食材の全てを渡す。
func reachableConnectionNodeIDs(foodIDs: Set<Food.ID>, master: Master) -> Set<String> {
    var reached = foodIDs
    // 線は上の段から順に並ぶため、1 回なめれば下の段まで届く
    for line in connectionLines(master: master) where reached.contains(line.from) {
        reached.insert(line.to)
    }
    return reached
}

/// つながりの画面に描く線を `connectionLines(master:)` の順で返す。食材の段から出る線は、たどっている食材 `shownFoodIDs` から出るものだけにし、
/// 食材でない段 (栄養素・腸内細菌・代謝物) から出る線は全て返す。`shownFoodIDs` が空の時は食材の段から出る線を返さない。
/// 食材の段の線を絞るのは、食材の全ての線が食材の段の上に重なって道筋が読めなくなるため (`documents/DIRECTION.md` の「決めたこと」)。
func drawnConnectionLines(master: Master, shownFoodIDs: Set<Food.ID>) -> [(from: String, to: String)] {
    // 食材の ID を集合にして引く (食材が成分表から作ったものを含めて 700 品目を超え、線ごとに食材の並びをなめると描くたびに遅くなるため)
    let foodIDs = Set(master.foods.map(\.id))
    return connectionLines(master: master).filter { line in shownFoodIDs.contains(line.from) || !foodIDs.contains(line.from) }
}

/// 菌が減る方向の線 (`Food.decreasedBacteriumIDs`) のうち、たどっている食材 `shownFoodIDs` から出るものを、同梱のデータの食材の順で返す。`from` は食材の ID、`to` は腸内細菌の ID。
/// `connectionLines(master:)` に入れないのは、光る道筋 (`reachableConnectionNodeIDs`) と集めた菌に数えないため。
func drawnConnectionDecreaseLines(master: Master, shownFoodIDs: Set<Food.ID>) -> [(from: Food.ID, to: Bacterium.ID)] {
    master.foods
        .filter { shownFoodIDs.contains($0.id) }
        .flatMap { food in (food.decreasedBacteriumIDs ?? []).map { (from: food.id, to: $0) } }
}

/// つながりの画面の段の要素 1 つの見え方。
enum ConnectionNodeAppearance: Equatable {
    /// たどっている食材から増える方向の線で届く要素。段の色で塗る
    case lit
    /// 光っておらず、たどっている食材の菌が減る方向の線の先にある腸内細菌。減る方向の色の破線の枠で出す
    case decreased
    /// どちらでもない要素。薄くして出す
    case dimmed
}

/// 段の要素の見え方を、光っているか `isLit` と菌が減る方向の線の先か `isDecreased` から決める。
/// 両方に当たる菌 (同じ期間に肉と、その菌を増やす食材を食べた時) は光っている方を出す。増える方向の道筋は利用者が集めた菌で、減る方向は研究の報告の紹介にとどめるため (`documents/DIRECTION.md` の 2026-12-17 の行)
func connectionNodeAppearance(isLit: Bool, isDecreased: Bool) -> ConnectionNodeAppearance {
    if isLit {
        return .lit
    }
    return isDecreased ? .decreased : .dimmed
}

/// 食材 `food` の菌が減る方向の線の先の腸内細菌を、同梱のデータの菌の順で返す。線を持たない食材 (nil か空) は空を返し、つながりの画面は空の時に菌が減る方向のカードを出さない。
func decreasedBacteria(food: Food, master: Master) -> [Bacterium] {
    master.bacteria.filter { (food.decreasedBacteriumIDs ?? []).contains($0.id) }
}

/// つながりの画面の食材の段に並べる食材を、同梱のデータの順で返す。1 品ずつ選んで入れた食材 (`Food.isCommon`) の全てと、見ている期間に食べた食材 `eatenFoodIDs` を並べる。
/// 成分表から作った食材の全てを並べないのは、700 品目を超える名前が 1 つの画面に並んで読めなくなるため (`documents/DIRECTION.md` の 2026-12-15 の行)。
func connectionTierFoods(master: Master, eatenFoodIDs: Set<Food.ID>) -> [Food] {
    master.foods.filter { $0.isCommon || eatenFoodIDs.contains($0.id) }
}

/// つながりの画面で線を描く順に、描く線 (`drawnConnectionLines(master:shownFoodIDs:)`) と光るかを返す。
/// 線は `from` が `litNodeIDs` に入る時に光る。光らない線を先に、光る線を後に並べ、それぞれの中は `drawnConnectionLines` の順にする (光る線を光らない線の上に重ねて描くため)。
func connectionLinesInDrawingOrder(master: Master, shownFoodIDs: Set<Food.ID>, litNodeIDs: Set<String>) -> [(from: String, to: String, isLit: Bool)] {
    // sorted は同じ順位の要素の順を保たないため、光らない線と光る線を別々に取り出してつなぐ
    [false, true].flatMap { isLit in
        drawnConnectionLines(master: master, shownFoodIDs: shownFoodIDs)
            .filter { litNodeIDs.contains($0.from) == isLit }
            .map { (from: $0.from, to: $0.to, isLit: isLit) }
    }
}

/// `interval` の中 (始まりを含み、終わりを含まない) に食べたものの記録がある食材の ID を返す。つながりの画面の集めた菌からたどる道筋の起点と、健康への作用の画面の内訳の食材に使う。
/// 記録が食材にまとめた食品の ID を指す時は、まとめた先の食材の ID を返す (`food(id:master:)`)。同梱のデータに無い ID の記録は入れない。
func eatenFoodIDs(meals: [MealRecord], interval: DateInterval, master: Master) -> Set<Food.ID> {
    Set(meals.filter { interval.start <= $0.eatenDateTime && $0.eatenDateTime < interval.end }.compactMap { food(id: $0.foodID, master: master)?.id })
}
