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
        #if DEVELOPER_MENU
            case .gutPostByClaude: "腸内SNS の投稿を Claude で作る"
        #endif
        }
    }

    /// 説明の画面の「送り先」に出す、送り先とその道
    var destination: String {
        switch self {
        case .gutPost: "Apple の Private Cloud Compute\nApple のサーバーで動く Apple の AI に\nこの端末から送ります"
        #if DEVELOPER_MENU
            case .gutPostByClaude: "Anthropic の Claude\nきんぐらむのサーバーを通して\nAnthropic のサーバーへ送ります"
        #endif
        }
    }

    /// 説明の画面のいちばん上に出す、何のために何を送るかの 1 文。どの機能も腸内SNS の投稿を作るため同じ
    var headline: String { "投稿を作るために\nその日の記録の一部を送ります" }

    /// 送るもの。プライバシーポリシーの「Apple の Private Cloud Compute に送る情報」と同じものを書く。どの機能も同じ `GutPostRequest` を送るため同じ
    var sentItems: [String] { ["その日に食べたものの名前と量", "その日に歩いた分数の合計", "お通じがあったこととその時に旅立った菌の数"] }

    /// 送らないもの。どの機能も同じ `GutPostRequest` を送るため同じ
    var notSentItems: [String] { ["お通じの形と実感", "自分で追加した活動の種類とその記録"] }

    /// 許可しない時に起きること。どの機能も同じ
    var deniedResult: String { "送らずに\nアプリに入っている見本の投稿を出します" }

    /// 腸を公開している時に、作ったものがどこに置かれ誰に見えるか。どの機能も作った投稿を公開の投稿にするため同じ
    var publishedNote: String? { "作った投稿をきんぐらむのサーバーに置き\nフォローした人に見せます" }

    /// 許可するボタンの文字。どの機能も同じ
    var allowButtonTitle: String { "送って投稿を作る" }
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
                    Text(feature.destination)
                }
                if let publishedNote = feature.publishedNote {
                    Section("腸を公開している時") {
                        Text(publishedNote)
                    }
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
