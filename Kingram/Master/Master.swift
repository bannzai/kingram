/// アプリに同梱するデータの全体。同梱の Master.json の中身で、つながりの 5 段 (食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用) と段の間の線を持つ。
/// 記録からは各 struct の ID で参照する。
struct Master: Codable {
    /// 1 段目の食材
    var foods: [Food]
    /// 2 段目の栄養素
    var nutrients: [Nutrient]
    /// 3 段目の腸内細菌
    var bacteria: [Bacterium]
    /// 4 段目の代謝物
    var metabolites: [Metabolite]
    /// 5 段目の健康への作用
    var effects: [Effect]
}
