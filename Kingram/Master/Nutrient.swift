/// 栄養素。つながりの 2 段目。
struct Nutrient: Codable, Identifiable {
    /// 例: "nutrient:kingram:inulin"
    typealias ID = String
    /// 栄養素の ID
    var id: ID
    /// 画面に出す栄養素の名前
    var name: String
    /// 3 段目への線
    var bacteriumIDs: [Bacterium.ID]
}
