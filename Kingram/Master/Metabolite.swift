/// 代謝物。つながりの 4 段目。
struct Metabolite: Codable, Identifiable {
    /// 例: "metabolite:kingram:butyrate"
    typealias ID = String
    /// 代謝物の ID
    var id: ID
    /// 画面に出す代謝物の名前
    var name: String
    /// 5 段目への線
    var effectIDs: [Effect.ID]
}
