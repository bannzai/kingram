/// 健康への作用。つながりの 5 段目で、健康への作用の画面の 1 行。
struct Effect: Codable, Identifiable {
    /// 例: "effect:kingram:bowel-movement"
    typealias ID = String
    /// 領域の ID
    var id: ID
    /// 画面に出す領域の名前
    var name: String
    /// 菌の一般的な働きの紹介。利用者本人への効果としては書かない
    var summary: String
}
