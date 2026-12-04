import Foundation

/// いいねの数を画面に出す文字にする。1 万未満は 3 桁区切り (3,102)、1 万以上は万の単位で小数 1 桁までにし、2 桁目より下は切り捨てる (19,999 は 1.9万)。
/// 小数が 0 の時は小数を出さない (12万)。
func formattedLikes(likes: Int) -> String {
    // 10_000: 見本 (`documents/design/mock-2026-12-04/index.html`) が 8,421 を 3 桁区切りで、2.4万・12万 を万の単位で出しているため、万から単位を替える
    guard likes >= 10_000 else {
        // ja_JP: 3 桁区切りの記号を端末の言語の設定によらず見本と同じ「,」にするため
        return likes.formatted(.number.locale(Locale(identifier: "ja_JP")))
    }
    // 1_000: 万の 0.1 にあたる数。見本の 2.4万 のように小数 1 桁まで出すため
    let tenthsOfTenThousand = likes / 1_000
    return tenthsOfTenThousand % 10 == 0
        ? "\(tenthsOfTenThousand / 10)万" : "\(tenthsOfTenThousand / 10).\(tenthsOfTenThousand % 10)万"
}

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
