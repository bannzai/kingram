import Foundation
import SwiftData

/// 食べたもの 1 件。食材 1 つと、任意の量。
@Model final class MealRecord {
    /// 記録の ID の型
    typealias ID = UUID
    /// 記録の ID
    var id: ID
    /// 食べた日時
    var eatenDateTime: Date
    /// 同梱の Food.id。食物繊維の量などの値は写さず、読む時に Food から引く
    /// (成分表の値を直した時に、過去の記録にも直した値が出るようにするため)
    var foodID: Food.ID
    /// 食べた量 (g)。量を入れずに記録した時は nil
    var grams: Double?

    /// 記録を作る。`id` を省くと新しい記録として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), eatenDateTime: Date, foodID: Food.ID, grams: Double?) {
        self.id = id
        self.eatenDateTime = eatenDateTime
        self.foodID = foodID
        self.grams = grams
    }
}
