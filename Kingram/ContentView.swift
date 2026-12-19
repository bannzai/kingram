import SwiftUI

/// 起動直後に出る画面。iOS の標準のタブバーに 5 つのタブを並べ、各タブの画面を標準のナビゲーションバーの下に出す。
/// 開発者メニューのあるビルド (コンパイル条件 `DEVELOPER_MENU`) では、どのタブのナビゲーションバーの右にも開発者メニューを開くボタンを足す。
struct ContentView: View {
    /// 選んでいるタブ
    @State private var selectedTab: AppTab = .record
    /// 開かれた招待のリンク。届いたら腸内SNS のタブへ移る (腸内SNS の画面がフォローする)
    @Environment(InvitationInbox.self) private var invitationInbox
    /// フォローしている人のうんちの知らせを出すもの
    @Environment(StoolNoticeCenter.self) private var stoolNoticeCenter
    /// フォロー中の知らせを受け取るサーバー。Firebase の設定の無いビルドでは nil
    @Environment(\.kingramServer) private var server
    /// アプリが前に出ているか。前に出るたびに、フォローしている人のうんちの知らせを確かめる
    @Environment(\.scenePhase) private var scenePhase
    /// 腸内SNS の自分の腸のタイムライン。記録の後に腸内SNS のタブを開く前から投稿を受け取っておくため、タブの外で持つ (issue #90)
    @State private var gutSNSTimeline = GutSNSTimeline()

    /// 最初に `initialTab` のタブを選んだ画面を作る。App Store のスクリーンショットは、写すタブを選んだ状態で起動する
    init(initialTab: AppTab = .record) {
        _selectedTab = State(initialValue: initialTab)
    }

    /// 5 つのタブ
    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(AppTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    NavigationStack {
                        screen(tab: tab)
                            // 記録・つながり・菌の画面はスクロールの外 (日付や期間の切り替え・腸の絵) を上に持ち、大きいタイトルが縮まずに中身の高さを取るため、5 つのタブで小さいタイトルにそろえる
                            .navigationBarTitleDisplayMode(.inline)
                            #if DEVELOPER_MENU
                                .developerMenuToolbar()
                            #endif
                    }
                }
            }
        }
        .tint(Palette.green)
        .background {
            GutPostPrefetcher(timeline: gutSNSTimeline)
        }
        // initial: メンテナンス中かを読む間 (この画面を出す前) に開かれた招待のリンクも、出した時に腸内SNS へ移すため
        .onChange(of: invitationInbox.followCode, initial: true) { _, followCode in
            if followCode != nil {
                selectedTab = .gutSNS
            }
        }
        .overlay {
            if let notice = stoolNoticeCenter.presentedNotice {
                StoolNoticeOverlay(notice: notice) {
                    withAnimation { stoolNoticeCenter.dismiss(noticeID: notice.id) }
                }
            }
        }
        .animation(.spring, value: stoolNoticeCenter.presentedNotice)
        // アプリを開いた時 (前に出た時) に、フォローしている人の期限の内側の知らせを確かめる (issue #30)
        .task(id: scenePhase) {
            guard scenePhase == .active, let server else { return }
            await presentFollowingStoolNotices(server: server, noticeCenter: stoolNoticeCenter)
        }
    }

    /// タブごとの画面。各画面が自分のナビゲーションバーのタイトルを決める
    @ViewBuilder private func screen(tab: AppTab) -> some View {
        switch tab {
        case .record: RecordScreen()
        case .connection: ConnectionTabScreen()
        case .bacteria: BacteriaScreen()
        case .review: ReviewScreen()
        case .gutSNS: GutSNSScreen(timeline: gutSNSTimeline)
        }
    }
}

#Preview {
    // Preview は端末の保存データに触れないよう、保存しない入れ物を使う (`.claude/rules/swiftdata.md`)
    ContentView()
        .environment(InvitationInbox())
        .environment(StoolNoticeCenter(userDefaults: nil))
        .environment(AIConsentStore(userDefaults: nil))
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
