import Foundation

/// 投稿した日時を、今からどれだけ前かの文字にする (見本の「3 分前」「1 時間前」の形)。
/// 1 分未満と、今より後の日時は「たった今」。1 日以上前は「N 日前」。
func relativePostTime(postedDateTime: Date, now: Date) -> String {
    let seconds = Int(now.timeIntervalSince(postedDateTime))
    // 60・3_600・86_400: 1 分・1 時間・1 日の秒数。見本の「分前」「時間前」の単位の切り替え目
    switch seconds {
    case ..<60: return "たった今"
    case ..<3_600: return "\(seconds / 60) 分前"
    case ..<86_400: return "\(seconds / 3_600) 時間前"
    default: return "\(seconds / 86_400) 日前"
    }
}
