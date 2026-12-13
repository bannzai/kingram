import Foundation
import SwiftData

/// 利用者が足した活動の種類 (`CustomActivityKind`) の記録 1 件。歩いた記録と同じく、した時間を分で持つ。
/// 菌の数の計算・ふりかえり・サーバーへ送る記録には使わない (どれも歩いた分数だけを読む)。
@Model final class CustomActivityRecord {
    /// 記録の ID の型
    typealias ID = UUID
    /// 記録の ID
    var id: ID
    /// この記録の種類の `CustomActivityKind.id`。種類の名前は写さず、読む時に種類から引く (名前を直した時に過去の記録にも直した名前が出るようにするため)
    var kindID: CustomActivityKind.ID
    /// した日時
    var doneDateTime: Date
    /// した時間 (分)
    var minutes: Int

    /// 記録を作る。`id` を省くと新しい記録として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), kindID: CustomActivityKind.ID, doneDateTime: Date, minutes: Int) {
        self.id = id
        self.kindID = kindID
        self.doneDateTime = doneDateTime
        self.minutes = minutes
    }
}
