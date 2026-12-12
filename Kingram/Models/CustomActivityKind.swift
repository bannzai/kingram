import Foundation
import SwiftData

/// 利用者が足した活動の種類 1 つ (例: 水泳)。歩いた記録 (`WalkRecord`) と別に、記録の画面に種類の名前の区切りとして並ぶ。
/// 種類の記録は `CustomActivityRecord` が `kindID` でこの種類を指す。
@Model final class CustomActivityKind {
    /// 種類の ID の型
    typealias ID = UUID
    /// 種類の ID
    var id: ID
    /// 利用者が付けた種類の名前
    var name: String
    /// 種類を足した日時。記録の画面に足した順で並べるために使う
    var createdDateTime: Date

    /// 種類を作る。`id` を省くと新しい種類として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), name: String, createdDateTime: Date) {
        self.id = id
        self.name = name
        self.createdDateTime = createdDateTime
    }
}
