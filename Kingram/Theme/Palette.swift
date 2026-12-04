import SwiftUI

/// 全画面で共通に使う色。承認済みの見本 (`documents/design/mock-2026-12-04/index.html`) の色で、生成りの背景に緑を基調にする。
enum Palette {
    /// 画面の背景 (生成り)
    static let background = Color(hex: 0xF3F1EA)
    /// 本文の文字
    static let ink = Color(hex: 0x23291F)
    /// 補足の文字
    static let sub = Color(hex: 0x6D7466)
    /// 区切りの線
    static let line = Color(hex: 0xE3E0D6)
    /// カードの背景
    static let card = Color.white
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
    /// 記録の無い日の印
    static let empty = Color(hex: 0xD5D1C4)
    /// ふりかえりで、お通じの日までの期間の列の背景
    static let lookback = Color(hex: 0xF1EDE1)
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
