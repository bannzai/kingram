import Foundation
import SwiftData

/// 歩いた記録 1 件。利用者が足した活動の種類の記録は `CustomActivityRecord` に持つ。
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
