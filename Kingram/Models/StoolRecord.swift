import Foundation
import SwiftData

/// お通じ 1 回。
@Model final class StoolRecord {
    /// 記録の ID の型
    typealias ID = UUID
    /// 記録の ID
    var id: ID
    /// お通じがあった日時
    var passedDateTime: Date
    /// お通じの形
    var form: StoolForm

    /// 記録を作る。`id` を省くと新しい記録として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), passedDateTime: Date, form: StoolForm) {
        self.id = id
        self.passedDateTime = passedDateTime
        self.form = form
    }
}
