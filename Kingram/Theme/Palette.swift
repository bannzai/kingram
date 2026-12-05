import SwiftUI

/// 画面の中身を表す色。値は承認済みの見本 (`documents/design/mock-2026-12-04/index.html`) の色で、緑を基調にする。
/// 文字・背景・区切りの線は iOS の標準の色 (`Color.primary`・`Color(.systemGroupedBackground)` 等) を使い、ここには置かない (ダークモードで標準のナビゲーションバー・タブバーと色をそろえるため)。
enum Palette {
    /// 基調の緑。選んでいるタブにも使う
    static let green = Color(hex: 0x3F7D4E)
    /// 薄い緑
    static let greenSoft = Color(hex: 0xE4EFE2)
    /// 育菌の印。見本では基調の緑と別の名前 (`--grow`) で同じ色のため、基調の緑を使う
    static let grow = green
    /// 補菌の印
    static let add = Color(hex: 0xC9577A)
    /// お通じ
    static let stool = Color(hex: 0x8A5A33)
    /// 集めた菌の数の印
    static let collectedBacteria = Color(hex: 0xE0913A)
    /// 歩いた時間の印
    static let walk = Color(hex: 0x2F97A8)
    /// 記録の無い日の印。ダークモードでも背景から見分けられるよう、標準の灰色にする
    static let empty = Color(.systemGray4)
    /// ふりかえりで、お通じの日までの期間の列の背景。上に標準の色の文字を載せるため、ダークモードで暗くなる標準の塗りにする
    static let lookback = Color(.tertiarySystemFill)
}

extension Color {
    /// 0xRRGGBB の数から色を作る。
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
