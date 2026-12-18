import Foundation
import Observation

/// 利用者のデータを外部の AI に送る機能。送るものと送り先が機能ごとに違うため、許可も機能ごとに聞く
/// (写真から食材を選ぶ機能は、Claude を使わない版にするため外した。issue #147)
nonisolated enum AIConsentFeature: String, CaseIterable, Identifiable {
    /// 腸内SNS の自分の腸の投稿を Apple の Private Cloud Compute に作ってもらう。その日の記録の一部 (`GutPostRequest`) を端末から送る
    case gutPost
    #if DEVELOPER_MENU
        /// 腸内SNS の自分の腸の投稿を、自分のサーバーを通して Anthropic の Claude に作ってもらう。開発者メニューで Claude の道を選んだ時だけ使う。
        /// 送り先が `gutPost` と違うため、許可を分けて聞く (Apple に送る許可で Claude に送らないため)
        case gutPostByClaude
    #endif

    /// 機能を見分ける名前
    var id: String { rawValue }

    /// 答えを書く UserDefaults のキー。変えると前に答えた許可を読めなくなるため、この形を変えない。
    /// `gutPost` は送り先の名前を含める: 送り先を Anthropic の Claude (キーは `aiConsent.gutPost`) から Apple の Private Cloud Compute に変えた時 (issue #147)、
    /// Claude に送ることへの許可を Apple に送ることへの許可として使わず、聞き直すため。
    /// `gutPostByClaude` は、送り先が Claude だった時の許可のキーをそのまま読む (同じ送り先への許可のため)
    var userDefaultsKey: String {
        switch self {
        case .gutPost: "aiConsent.gutPost.privateCloudCompute"
        #if DEVELOPER_MENU
            case .gutPostByClaude: "aiConsent.gutPost"
        #endif
        }
    }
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
