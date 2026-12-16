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
    /// 可食部 100 g あたりの水溶性食物繊維の量 (g)。日本食品標準成分表 (八訂) 増補 2023 年の炭水化物成分表の食物繊維の表の値で、表に値の無い食材は nil。
    /// AOAC.2011.25 法の値 (低分子量と高分子量の和) があればそれを、無ければプロスキー変法の値を使う (`fiberGramsPer100g` と同じ測り方にそろえるため)
    var solubleFiberGramsPer100g: Double?
    /// 可食部 100 g あたりの不溶性食物繊維の量 (g)。出どころと nil の意味は `solubleFiberGramsPer100g` と同じ
    var insolubleFiberGramsPer100g: Double?
    /// 可食部 100 g あたりの難消化性でん粉の量 (g)。出どころと nil の意味は `solubleFiberGramsPer100g` と同じ。`insolubleFiberGramsPer100g` の内数
    var resistantStarchGramsPer100g: Double?
    /// 育菌・補菌の印。印の無い食材 (肉など) は nil
    var role: FoodRole?
    /// 2 段目への線
    var nutrientIDs: [Nutrient.ID]
    /// ふだん食べる物として 1 品ずつ選んで入れた食材か。false の食材は、日本食品標準成分表の食品から `tools/mext-foods/generate_foods.py` が作ったもの (issue #122)。
    /// true の食材は、食材を選ぶ画面で先に並べ、つながりの画面の食材の段に食べていなくても並べ、写真の解析の候補にする (`documents/DIRECTION.md` の 2026-12-15 の行)
    var isCommon: Bool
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
