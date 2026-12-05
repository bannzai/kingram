import Foundation
import Testing

@testable import Kingram

/// 腸内SNS の投稿のいいねの数と時刻の書き方のテスト。期待値は見本 (`documents/design/mock-2026-12-04/index.html`) の書き方。
struct GutPostFormattingTests {
    /// 1 万未満は 3 桁区切り、1 万以上は万の単位で小数 1 桁まで (切り捨て)、小数が 0 なら小数を出さない。
    @Test(arguments: [
        (0, "0"),
        (41, "41"),
        (3_102, "3,102"),
        (9_999, "9,999"),
        (10_000, "1万"),
        (10_999, "1万"),
        (19_999, "1.9万"),
        (24_000, "2.4万"),
        (120_000, "12万"),
    ])
    func likes(likes: Int, expected: String) {
        #expect(formattedLikes(likes: likes) == expected)
    }

    /// 1 分未満は「たった今」、1 時間未満は分、1 日未満は時間、それ以上は日で、単位の切り替え目の前後で数が変わる。
    @Test(arguments: [
        (-30.0, "たった今"),
        (0, "たった今"),
        (59, "たった今"),
        (60, "1 分前"),
        (180, "3 分前"),
        (3_599, "59 分前"),
        (3_600, "1 時間前"),
        (86_399, "23 時間前"),
        (86_400, "1 日前"),
        (172_800, "2 日前"),
    ])
    func relativeTime(secondsAgo: Double, expected: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(relativePostTime(postedDateTime: now.addingTimeInterval(-secondsAgo), now: now) == expected)
    }
}
