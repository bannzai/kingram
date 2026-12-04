import Foundation
import SwiftData

/// 実感 1 件。1 日の実感を、どの日かと 3 つの値 (どれも 1〜5) で持つ。
@Model final class FeelingRecord {
    /// 記録の ID の型
    typealias ID = UUID
    /// 記録の ID
    var id: ID
    /// どの日の実感か (その日の 0 時)
    var feltDate: Date
    /// おなかの軽さ (1〜5。5 が軽い)
    var bellyLightness: Int
    /// 肌の調子 (1〜5。5 が良い)
    var skinCondition: Int
    /// 気分 (1〜5。5 が良い)
    var mood: Int

    /// 記録を作る。`id` を省くと新しい記録として新しい UUID を振る。
    /// SwiftData の `@Model` は class で memberwise initializer が無いため書く
    init(id: ID = UUID(), feltDate: Date, bellyLightness: Int, skinCondition: Int, mood: Int) {
        self.id = id
        self.feltDate = feltDate
        self.bellyLightness = bellyLightness
        self.skinCondition = skinCondition
        self.mood = mood
    }
}
