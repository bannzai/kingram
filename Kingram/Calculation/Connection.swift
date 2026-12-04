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

/// 食材 `foodID` から `connectionLines(master:)` の線を下の段へたどって届く ID を、食材自身を含めて返す。
/// つながりの画面で光らせる段の要素で、線は `from` がこの集合に入るものが光る。
func reachableConnectionNodeIDs(foodID: Food.ID, master: Master) -> Set<String> {
    var reached: Set<String> = [foodID]
    // 線は上の段から順に並ぶため、1 回なめれば下の段まで届く
    for line in connectionLines(master: master) where reached.contains(line.from) {
        reached.insert(line.to)
    }
    return reached
}
