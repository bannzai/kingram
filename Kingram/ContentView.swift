import SwiftUI

/// 起動直後に出る画面。画面の下に 6 つのタブを並べ、選んだタブの画面を出す。
/// iPhone の標準のタブ (TabView) は 5 つ目から「その他」にまとめて下に並ばないため (CI の UI テストで、5 つ目のふりかえりのタブが画面の下に無かった)、承認済みの見本 (`documents/design/mock-2026-12-04/index.html`) の文字だけのタブを自前で並べる。
struct ContentView: View {
    /// 選んでいるタブ
    @State private var selectedTab: AppTab = .record

    /// 選んだタブの画面と、画面の下のタブ
    var body: some View {
        screen(tab: selectedTab)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            // 文字の大きさ・太さ・色・上下の余白は見本の `.tabs` (文字 10px、余白 上 9px・下 13px) に合わせ、余白は 4 の刻みに寄せた。
                            // 0.8: 幅の狭い iPhone (幅 375pt) で 6 等分した幅に「健康への作用」(6 文字) が 10pt で収まらない時に、8pt まで縮めて 1 行に収める
                            Text(tab.title)
                                .font(.system(size: 10, weight: tab == selectedTab ? .bold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(tab == selectedTab ? Palette.green : Palette.sub)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 8)
                                .padding(.bottom, 12)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tab_\(tab.id)")
                        .accessibilityAddTraits(tab == selectedTab ? .isSelected : [])
                    }
                }
                .background(Palette.card)
                .overlay(alignment: .top) {
                    Rectangle().fill(Palette.line).frame(height: 1)
                }
            }
    }

    /// タブごとの画面。
    @ViewBuilder private func screen(tab: AppTab) -> some View {
        switch tab {
        case .record: RecordScreen()
        case .connection: ConnectionScreen()
        case .healthEffect: HealthEffectScreen()
        case .bacteria: BacteriaScreen()
        case .review: ReviewScreen()
        case .gutSNS: GutSNSScreen()
        }
    }
}

#Preview {
    ContentView()
}
