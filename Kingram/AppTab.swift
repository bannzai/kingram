/// 画面の下に並ぶ 6 つのタブ。並びの順が、画面の下のタブの左からの順。
enum AppTab: String, CaseIterable, Identifiable {
    case record
    case connection
    case healthEffect = "health_effect"
    case bacteria
    case review
    case gutSNS = "gut_sns"

    /// UI テストからタブと画面を見分けるための名前 (`tab_<id>`・`screen_title_<id>`)
    var id: String { rawValue }

    /// タブと画面に出す名前
    var title: String {
        switch self {
        case .record: "記録"
        case .connection: "つながり"
        case .healthEffect: "健康への作用"
        case .bacteria: "菌"
        case .review: "ふりかえり"
        case .gutSNS: "腸内SNS"
        }
    }
}
