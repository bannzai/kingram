import SwiftUI

/// つながりのタブの画面。上の切り替えで、つながりの画面と健康への作用の画面を行き来する。
/// ナビゲーションバーのタイトルは、切り替えで出している画面の名前にする。
struct ConnectionTabScreen: View {
    /// つながりのタブの中で切り替える画面
    enum Page: String, CaseIterable, Identifiable {
        /// 食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用 の 5 段の図
        case connection
        /// 健康への作用の領域の一覧
        case healthEffect = "health_effect"

        /// 画面を見分ける名前
        var id: String { rawValue }

        /// 切り替えとナビゲーションバーのタイトルに出す名前
        var title: String {
            switch self {
            case .connection: AppTab.connection.title
            case .healthEffect: "健康への作用"
            }
        }
    }

    /// 出している画面。開いた時はつながりの画面
    @State private var page: Page = .connection

    /// 上に切り替え、その下に選んだ画面
    var body: some View {
        VStack(spacing: 0) {
            Picker("画面", selection: $page) {
                ForEach(Page.allCases) { page in
                    Text(page.title).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityIdentifier("connection_page_picker")
            switch page {
            case .connection: ConnectionScreen()
            case .healthEffect: HealthEffectScreen()
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(page.title)
    }
}

#Preview {
    NavigationStack {
        ConnectionTabScreen()
            .environment(try! TuningStore())
            .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
    }
}
