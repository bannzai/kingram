/// お通じの形。記録の画面の 5 つの選択肢。
/// 保存した記録が rawValue を持つため、rawValue は一度配った後に変えない。
enum StoolForm: String, Codable, CaseIterable {
    /// コロコロ
    case pellets
    /// かたい
    case hard
    /// バナナ
    case banana
    /// やわらか
    case soft
    /// 水っぽい
    case watery

    /// 画面に出す形の名前
    var title: String {
        switch self {
        case .pellets: "コロコロ"
        case .hard: "かたい"
        case .banana: "バナナ"
        case .soft: "やわらか"
        case .watery: "水っぽい"
        }
    }
}
