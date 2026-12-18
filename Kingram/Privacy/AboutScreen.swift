import SwiftUI

/// 問い合わせ先のメールアドレス。issue #144 と公開サイトのプライバシーポリシー (issue #143) が窓口として載せている公開のアドレス
let kingramSupportEmailAddress = "bannzai.app@gmail.com"

/// 「このアプリについて」の画面。外部の AI に送るかの切り替え、プライバシーポリシー・利用規約・問い合わせ先、食品成分表の出典を並べる。
/// 出典の表記は、文部科学省が二次利用する時に求める「日本食品標準成分表（八訂）増補2023年から引用」を、記録の画面ではなくこの画面に 1 行で置く
/// (`documents/PROJECT.md`「実装の前に確かめること」。出典の文言は https://www.mext.go.jp/a_menu/syokuhinseibun/ )
struct AboutScreen: View {
    /// 外部の AI に送るかの答え
    @Environment(AIConsentStore.self) private var aiConsentStore
    /// 閉じる
    @Environment(\.dismiss) private var dismiss

    /// 切り替え・リンク・出典の一覧
    var body: some View {
        NavigationStack {
            List {
                Section {
                    consentToggle(feature: .gutPost)
                } header: {
                    Text("Apple の AI に送る")
                } footer: {
                    Text("オンの時だけ Apple の Private Cloud Compute に送ります\n送るものはプライバシーポリシーに書いています")
                }
                #if DEVELOPER_MENU
                    Section {
                        consentToggle(feature: .gutPostByClaude)
                    } header: {
                        Text("Anthropic の Claude に送る (開発者メニュー)")
                    } footer: {
                        Text("開発者メニューで投稿を作るモデルに Claude を選んだ時だけ使います")
                    }
                #endif
                Section {
                    Link("プライバシーポリシー", destination: kingramPrivacyPolicyURL)
                        .accessibilityIdentifier("about_privacy_policy")
                    Link("利用規約", destination: kingramTermsURL)
                        .accessibilityIdentifier("about_terms")
                    Link(destination: URL(string: "mailto:\(kingramSupportEmailAddress)")!) {
                        LabeledContent("お問い合わせ", value: kingramSupportEmailAddress)
                    }
                    .accessibilityIdentifier("about_contact")
                }
                Section("出典") {
                    Text("日本食品標準成分表（八訂）増補2023年から引用")
                        .accessibilityIdentifier("about_food_composition_source")
                }
            }
            .navigationTitle("このアプリについて")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .tint(Palette.green)
        .accessibilityIdentifier("about_screen")
    }

    /// `feature` に送ってよいかの切り替え
    private func consentToggle(feature: AIConsentFeature) -> some View {
        Toggle(feature.title, isOn: allowedBinding(feature: feature))
            .accessibilityIdentifier("about_ai_consent_\(feature.rawValue)")
    }

    /// `feature` を送ってよいかの切り替えの値。まだ聞いていない時はオフ
    private func allowedBinding(feature: AIConsentFeature) -> Binding<Bool> {
        Binding(
            get: { aiConsentStore.isAllowed(feature: feature) },
            set: { isAllowed in aiConsentStore.record(answer: isAllowed ? .allowed : .denied, feature: feature) })
    }
}
