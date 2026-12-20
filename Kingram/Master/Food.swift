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
    /// 可食部 100 g あたりの水溶性食物繊維の量 (g)。日本食品標準成分表 (八訂) 増補 2023 年の炭水化物成分表の食物繊維の表の値で、表に値の無い食材と、水溶性と不溶性を分けて測っていない食材 (海藻等) は nil
    var solubleFiberGramsPer100g: Double?
    /// 可食部 100 g あたりの不溶性食物繊維の量 (g)。出どころと nil の意味は `solubleFiberGramsPer100g` と同じ
    var insolubleFiberGramsPer100g: Double?
    /// 可食部 100 g あたりの難消化性でん粉の量 (g)。出どころと nil の意味は `solubleFiberGramsPer100g` と同じ
    var resistantStarchGramsPer100g: Double?
    /// 育菌・補菌の印。印の無い食材 (肉など) は nil
    var role: FoodRole?
    /// 2 段目への線
    var nutrientIDs: [Nutrient.ID]
    /// 研究でこの食べ物を多く含む食事のあとに減ったと報告された腸内細菌への線 (菌が減る方向。issue #123)。線を持つ食材だけが持ち、ほかは nil。
    /// 集めた菌の数と育菌・補菌の印には使わず、つながりの画面に見せるだけにする (`documents/DIRECTION.md` の 2026-12-17 の行)
    var decreasedBacteriumIDs: [Bacterium.ID]?
    /// この食材にまとめた、日本食品標準成分表の同じ食材の食品 (調理の状態・皮の有無などだけが違う食品) の ID。前の版が別の食材として配った ID で、
    /// 保存した記録がこの ID を指している時はこの食材として扱う (`food(id:master:)`)。まとめた食品の無い食材は nil
    var mergedFoodIDs: [Food.ID]?
    /// ふだん食べる物として 1 品ずつ選んで入れた食材か。false の食材は、日本食品標準成分表の食品から `tools/mext-foods/generate_foods.py` が作ったもの (issue #122)。
    /// true の食材は、食材を選ぶ画面 (`isPickable` が true の食材だけを出す) で先に並べ、つながりの画面の食材の段に食べていなくても並べる (`documents/DIRECTION.md` の 2026-12-15 の行)
    var isCommon: Bool
    /// 食材を選ぶ画面に出す食材か。ふだん食べて菌との関係を出典つきで説明できる食材だけが true で、表 `tools/mext-foods/picker-foods.tsv` が決める (issue #169)。
    /// false の食材も、保存した記録が指す時は名前・食物繊維の量・集めた菌を持って表示する (`food(id:master:)` は絞らない)
    /// 既定値の false は、テストと Preview で作る食材のため。Master.json から読む時はこの値を使わず、キーが必須 (generate_foods.py が全ての食材に書く)
    var isPickable: Bool = false
    /// 食材を選ぶ画面の検索に当てる、名前のほかの呼び名 (この食材とまとめた食品の成分表の名前。「小麦粉」に対する「薄力粉 １等」など)。呼び名の無い食材は nil
    var searchNames: [String]?
    /// 1 つ分の量の目安。出どころを確かめられた食材だけが持ち、ほかは nil (`Kingram/Resources/README.md` の「資料で確かめたこと」)
    var amountGuide: FoodAmountGuide?
}

/// 食材 1 つ分 (1 本・1 個など) の量の目安。食べたものの量を直す画面に出す。
struct FoodAmountGuide: Codable {
    /// 1 つ分の数え方 (例: "1 本")
    var unit: String
    /// 1 つ分の重さ (g)。皮や根元など食べない部分を含む (出どころの表の値のまま)
    var grossGrams: Double
    /// 食べない部分の割合 (%)。日本食品標準成分表 (八訂) 増補 2023 年の、その食材の食品番号の廃棄率
    var refusePercent: Double
}

/// 食材に付ける印。
enum FoodRole: String, Codable {
    /// 育菌: 食物繊維で菌を育てる食材
    case grow
    /// 補菌: 発酵食品で菌を補う食材
    case add
}
