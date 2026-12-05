/// 画面の下のタブバーに並ぶ 5 つのタブ。並びの順が、タブバーの左からの順。
/// iPhone の標準のタブバーは 6 つ目から「その他」にまとめるため、5 つより増やさない (健康への作用はつながりのタブの中の切り替えで開く)。
enum AppTab: String, CaseIterable, Identifiable {
    case record
    case connection
    case bacteria
    case review
    case gutSNS = "gut_sns"

    /// タブを見分ける名前
    var id: String { rawValue }

    /// タブバーとナビゲーションバーのタイトルに出す名前
    var title: String {
        switch self {
        case .record: "記録"
        case .connection: "つながり"
        case .bacteria: "菌"
        case .review: "ふりかえり"
        case .gutSNS: "腸内SNS"
        }
    }

    /// タブバーに出す SF Symbols の名前
    var systemImage: String {
        switch self {
        case .record: "square.and.pencil"
        case .connection: "point.3.connected.trianglepath.dotted"
        case .bacteria: "circle.hexagongrid"
        case .review: "calendar"
        case .gutSNS: "bubble.left.and.bubble.right"
        }
    }
}
