/// 腸内細菌。つながりの 3 段目で、菌の画面にも出る。
struct Bacterium: Codable, Identifiable {
    /// 例: "bacterium:genus:bifidobacterium"。学名と分類の階級から作る
    typealias ID = String
    /// 菌の ID
    var id: ID
    /// 画面に出す菌の名前
    var name: String
    /// 菌の画面で描く色。"#RRGGBB"
    var colorHex: String
    /// 菌の画面で描く形
    var shape: BacteriumShape
    /// 4 段目への線
    var metaboliteIDs: [Metabolite.ID]
}

/// 菌の画面で描く菌の形。
enum BacteriumShape: String, Codable {
    /// Y 字
    case branched
    /// 棒
    case rod
    /// 球
    case coccus
}
