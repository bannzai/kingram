/// 食材。つながりの 1 段目。
struct Food: Codable, Identifiable {
    /// 例: "food:mext-8-2023:06084"。日本食品標準成分表 (八訂) 増補 2023 年の食品番号から作る
    typealias ID = String
    /// 食材の ID
    var id: ID
    /// 画面に出す食材の名前
    var name: String
    /// 可食部 100 g あたりの食物繊維の量 (g)。成分表の食物繊維総量
    var fiberGramsPer100g: Double
    /// 育菌・補菌の印。印の無い食材 (肉など) は nil
    var role: FoodRole?
    /// 2 段目への線
    var nutrientIDs: [Nutrient.ID]
}

/// 食材に付ける印。
enum FoodRole: String, Codable {
    /// 育菌: 食物繊維で菌を育てる食材
    case grow
    /// 補菌: 発酵食品で菌を補う食材
    case add
}
