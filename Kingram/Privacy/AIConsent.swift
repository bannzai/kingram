import Foundation
import Observation

/// 利用者のデータを外部の AI (Anthropic の Claude。サーバーを通して送る) に送る機能。送るものが機能ごとに違うため、許可も機能ごとに聞く
nonisolated enum AIConsentFeature: String, CaseIterable, Identifiable {
    /// 腸内SNS の自分の腸の投稿を作る。その日の記録の一部 (`GutPostRequest`) を送る
    case gutPost
    /// 食事の写真から食材を選ぶ。写真を送る
    case mealPhoto

    /// 機能を見分ける名前
    var id: String { rawValue }

    /// 答えを書く UserDefaults のキー。変えると前に答えた許可を読めなくなるため、生の値から作るこの形を変えない
    var userDefaultsKey: String { "aiConsent.\(rawValue)" }
}

/// 外部の AI に送ることへの利用者の答え。生の値を UserDefaults に書くため変えない
nonisolated enum AIConsentAnswer: String {
    /// 送ってよい
    case allowed
    /// 送らない
    case denied
}

/// 外部の AI に送ることへの利用者の答えを、機能ごとに持つもの。まだ聞いていない機能は答えを持たない。
/// 送る処理は、送る直前に `isAllowed(feature:)` を読み、false の時は送らない
@Observable final class AIConsentStore {
    /// 機能ごとの答え。まだ聞いていない機能は入っていない
    private(set) var answers: [AIConsentFeature: AIConsentAnswer]
    /// 答えを書く UserDefaults。nil の時はメモリにだけ持つ (UI テストで前の起動の答えを持ち越さないため)
    @ObservationIgnored private let userDefaults: UserDefaults?

    /// `userDefaults` から前に答えた許可を読んで作る。class には memberwise init が無いため書く
    init(userDefaults: UserDefaults?) {
        self.userDefaults = userDefaults
        answers = Dictionary(
            uniqueKeysWithValues: AIConsentFeature.allCases.compactMap { feature in
                userDefaults?.string(forKey: feature.userDefaultsKey).flatMap(AIConsentAnswer.init(rawValue:)).map { (feature, $0) }
            })
    }

    /// `feature` への答えを返す。まだ聞いていない時は nil
    func answer(feature: AIConsentFeature) -> AIConsentAnswer? {
        answers[feature]
    }

    /// `feature` で外部の AI に送ってよいかを返す。許可した時だけ true (まだ聞いていない時も false)
    func isAllowed(feature: AIConsentFeature) -> Bool {
        answers[feature] == .allowed
    }

    /// `feature` への答えを `answer` にして書く。同じ答えで何度呼んでも同じ状態になる
    func record(answer: AIConsentAnswer, feature: AIConsentFeature) {
        answers[feature] = answer
        userDefaults?.set(answer.rawValue, forKey: feature.userDefaultsKey)
    }
}
