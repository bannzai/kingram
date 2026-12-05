import SwiftUI

/// 起動直後に出る画面。iOS の標準のタブバーに 5 つのタブを並べ、各タブの画面を標準のナビゲーションバーの下に出す。
/// DEBUG ビルドでは、どのタブのナビゲーションバーの右にも開発者メニューを開くボタンを足す。
struct ContentView: View {
    /// 選んでいるタブ
    @State private var selectedTab: AppTab = .record

    /// 5 つのタブ
    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(AppTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    NavigationStack {
                        screen(tab: tab)
                            // 記録・つながり・菌の画面はスクロールの外 (日付や期間の切り替え・腸の絵) を上に持ち、大きいタイトルが縮まずに中身の高さを取るため、5 つのタブで小さいタイトルにそろえる
                            .navigationBarTitleDisplayMode(.inline)
                            #if DEBUG
                                .developerMenuToolbar()
                            #endif
                    }
                }
            }
        }
        .tint(Palette.green)
    }

    /// タブごとの画面。各画面が自分のナビゲーションバーのタイトルを決める
    @ViewBuilder private func screen(tab: AppTab) -> some View {
        switch tab {
        case .record: RecordScreen()
        case .connection: ConnectionTabScreen()
        case .bacteria: BacteriaScreen()
        case .review: ReviewScreen()
        case .gutSNS: GutSNSScreen()
        }
    }
}

#Preview {
    ContentView()
}
