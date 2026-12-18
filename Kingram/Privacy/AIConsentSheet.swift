import SwiftUI

/// プライバシーポリシーのページ。公開サイト (`docs/PrivacyPolicy.md`。issue #143) の URL
let kingramPrivacyPolicyURL = URL(string: "https://bannzai.github.io/kingram/PrivacyPolicy")!

/// 利用規約のページ。公開サイト (`docs/Terms.md`。issue #143) の URL
let kingramTermsURL = URL(string: "https://bannzai.github.io/kingram/Terms")!

extension AIConsentFeature {
    /// 説明の画面の題と、「このアプリについて」の切り替えの名前
    var title: String {
        switch self {
        case .gutPost: "腸内SNS の投稿を作る"
        case .mealPhoto: "写真から食材を選ぶ"
        }
    }

    /// 説明の画面のいちばん上に出す、何のために何を送るかの 1 文
    var headline: String {
        switch self {
        case .gutPost: "投稿を作るために\nその日の記録の一部を送ります"
        case .mealPhoto: "食材を選ぶために\n写真を送ります"
        }
    }

    /// 送るもの。プライバシーポリシーの「提供者のサーバーに送る情報」と同じものを書く
    var sentItems: [String] {
        switch self {
        case .gutPost: ["その日に食べたものの名前と量", "その日に歩いた分数の合計", "お通じがあったこととその時に旅立った菌の数"]
        case .mealPhoto: ["撮った写真か選んだ写真 (サーバーには保存しません)"]
        }
    }

    /// 送らないもの。無い時は空
    var notSentItems: [String] {
        switch self {
        case .gutPost: ["お通じの形と実感", "自分で追加した活動の種類とその記録"]
        case .mealPhoto: []
        }
    }

    /// 許可しない時に起きること
    var deniedResult: String {
        switch self {
        case .gutPost: "送らずに\nアプリに入っている見本の投稿を出します"
        case .mealPhoto: "写真を送りません\n食材は一覧から選んで記録できます"
        }
    }

    /// 許可するボタンの文字
    var allowButtonTitle: String {
        switch self {
        case .gutPost: "送って投稿を作る"
        case .mealPhoto: "送って食材を選ぶ"
        }
    }
}

/// 外部の AI に初めて送る前に、送るものと送り先を説明して、送ってよいかを聞く画面。
/// 押したボタンの答えを `AIConsentStore` に書いてから `onAnswer` を呼ぶ。答えずに閉じられないよう、出す側で `interactiveDismissDisabled` にする
struct AIConsentSheet: View {
    /// 聞く機能
    let feature: AIConsentFeature
    /// 答えを書いた後に呼ぶ。画面を閉じるのは呼ぶ側
    let onAnswer: (AIConsentAnswer) -> Void

    /// 答えを書く先
    @Environment(AIConsentStore.self) private var aiConsentStore

    /// 送るもの・送らないもの・送り先・許可しない時のことを並べ、下に許可する・しないのボタンを置く
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(feature.headline)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.primary)
                }
                Section("送るもの") {
                    ForEach(feature.sentItems, id: \.self) { item in
                        Text(item)
                    }
                }
                if !feature.notSentItems.isEmpty {
                    Section("送らないもの") {
                        ForEach(feature.notSentItems, id: \.self) { item in
                            Text(item)
                        }
                    }
                }
                Section("送り先") {
                    Text("Anthropic の AI (Claude)\nきんぐらむのサーバーを通して送ります")
                }
                Section("許可しない時") {
                    Text(feature.deniedResult)
                }
                Section {
                    Link("プライバシーポリシー", destination: kingramPrivacyPolicyURL)
                } footer: {
                    Text("あとから記録の画面の「このアプリについて」で変えられます")
                }
            }
            .navigationTitle(feature.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                // 8pt: 2 つのボタンを別の操作として離す間隔
                VStack(spacing: 8) {
                    Button {
                        answer(answer: .allowed)
                    } label: {
                        Text(feature.allowButtonTitle)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("ai_consent_allow")
                    Button("送らない") {
                        answer(answer: .denied)
                    }
                    .controlSize(.large)
                    .accessibilityIdentifier("ai_consent_deny")
                }
                .padding(16)
                .background(.bar)
            }
        }
        .tint(Palette.green)
        .accessibilityIdentifier("ai_consent_sheet_\(feature.rawValue)")
    }

    /// `answer` を書いてから `onAnswer` に渡す
    private func answer(answer: AIConsentAnswer) {
        aiConsentStore.record(answer: answer, feature: feature)
        onAnswer(answer)
    }
}
