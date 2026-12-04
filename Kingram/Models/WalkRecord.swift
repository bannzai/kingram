import Foundation
import SwiftData

/// 歩いた記録 1 件。活動は種類ごとに型を分ける (走った・筋トレ等を足す時は、その種類の型を新しく作る)。
@Model final class WalkRecord {
    /// 記録の ID の型
    typealias ID = UUID
    /// 記録の ID
    var id: ID
    /// 歩いた日時
    var walkedDateTime: Date
    /// 歩いた時間 (分)
    var minutes: Int

    /// 記録を作る。`id` を省くと新しい記録として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), walkedDateTime: Date, minutes: Int) {
        self.id = id
        self.walkedDateTime = walkedDateTime
        self.minutes = minutes
    }
}
