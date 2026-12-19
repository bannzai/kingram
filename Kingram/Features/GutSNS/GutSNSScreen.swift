import SwiftData
import SwiftUI

/// 腸内SNS の画面の上の切り替え。
enum GutSNSFeed: String, CaseIterable, Identifiable {
    /// 自分の腸の菌の投稿
    case mine
    /// フォローしている人の腸の菌の投稿
    case following

    /// 切り替えの ID
    var id: Self { self }

    /// 切り替えの文字
    var title: String {
        switch self {
        case .mine: "自分の腸"
        case .following: "フォロー中"
        }
    }
}

/// 腸内SNSの画面。上の切り替えで「自分の腸」と「フォロー中」の投稿をタイムラインに並べ、引っ張って更新すると、自分の腸は新しい投稿を上に足し、フォロー中は受け取り直す。
/// 自分の腸の投稿は、その日の記録をもとにアプリの入口が environment で渡す `GutPostSource` から受け取る (issue #29)。
/// フォロー中はサーバーから受け取り、誰の腸かの名前は出さない (issue #30)。サーバーが無いビルドでは切り替えを出さない。
struct GutSNSScreen: View {
    /// 自分の腸の投稿を受け取るもの
    @Environment(\.gutPostSource) private var gutPostSource
    /// フォロー中を受け取るサーバー。Firebase の設定の無いビルドでは nil
    @Environment(\.kingramServer) private var server
    /// 投稿者の菌の色と形を引く、同梱のデータ
    @Environment(\.master) private var master
    /// 旅立った菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 開かれた招待のリンク
    @Environment(InvitationInbox.self) private var invitationInbox
    /// うんちの知らせを出すもの
    @Environment(StoolNoticeCenter.self) private var stoolNoticeCenter
    /// その日の記録の一部を外部の AI に送ってよいかの答え。まだ聞いていない時は、この画面を開いた時に説明の画面を出して聞く
    @Environment(AIConsentStore.self) private var aiConsentStore

    /// 全部の食べたもの (旅立った菌の数を求めるため全部の日を読む)
    @Query private var meals: [MealRecord]
    /// 全部の歩いた記録
    @Query private var walks: [WalkRecord]
    /// 全部のうんち
    @Query private var stools: [StoolRecord]

    /// 選んでいる切り替え
    @State private var selectedFeed: GutSNSFeed = .mine
    /// 自分の腸のタイムラインの読み込みの状態。アプリの入口の画面が持ち、記録が変わった時に先に受け取っておく (`GutPostPrefetcher`)。
    /// タブを開くたびと引っ張るたびに受け取り直す (受け取り直す間は前に受け取った投稿を出したままにする)
    var timeline: GutSNSTimeline
    /// フォロー中のタイムラインの読み込みの状態
    @State private var followingTimeline = FollowingTimeline()
    /// 腸の公開とフォローの画面を出しているか
    @State private var isSharingSheetPresented = false
    /// 出している腸の公開とフォローの画面で、フォローか公開の状態を変えたか
    @State private var isSharingChangedInSheet = false
    /// 通報・ブロックを選んでいる投稿
    @State private var actionTargetPost: FollowingFeed.Post?
    /// 開かれた招待のリンクのフォローの ID。利用者がフォローすると決めるまで持つ (リンクは誰でも作れるため、確かめずにフォローしない)
    @State private var pendingInvitationFollowCode: String?
    /// 画面の下に出す、通報・ブロック・招待の結果の 1 行
    @State private var actionResultMessage: String?

    /// 切り替えと、段階に応じた中身。どの段階でも引っ張って更新できるよう、全体を 1 つのスクロールに置く。画面の名前はナビゲーションバーに出す
    var body: some View {
        ScrollView {
            // 12pt: 切り替え・結果の 1 行・一覧の枠を、別のまとまりとして離す間隔
            VStack(spacing: 12) {
                if server != nil {
                    Picker("表示する投稿", selection: $selectedFeed) {
                        ForEach(GutSNSFeed.allCases) { feed in
                            Text(feed.title).tag(feed)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("gut_sns_feed_picker")
                }
                if let actionResultMessage {
                    Text(actionResultMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("gut_sns_action_result")
                }
                switch selectedFeed {
                case .mine: mineContent
                case .following: followingContent
                }
            }
            // 8: ナビゲーションバーの下端から一覧の枠までを、ほかのタブの画面の中身の上の余白とそろえるため
            .padding(.top, 8)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppTab.gutSNS.title)
        .toolbar {
            if server != nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isSharingSheetPresented = true
                    } label: {
                        Image(systemName: "person.2")
                    }
                    .accessibilityLabel("腸の公開とフォロー")
                    .accessibilityIdentifier("gut_sns_sharing")
                }
            }
        }
        .refreshable {
            await load(isPulled: true)
        }
        .task(id: selectedFeed) {
            await load(isPulled: false)
        }
        // 答えが変わったら自分の腸を受け取り直す (許可した直後に、見本の代わりにモデルが作った投稿を出すため)
        .onChange(of: gutPostSource?.sendingConsentFeature.flatMap { aiConsentStore.answer(feature: $0) }) {
            Task { await load(isPulled: false) }
        }
        .sheet(item: gutPostConsentBinding) { feature in
            AIConsentSheet(feature: feature) { _ in }
                .interactiveDismissDisabled()
        }
        .task(id: invitationInbox.followCode) {
            guard let followCode = invitationInbox.followCode else { return }
            pendingInvitationFollowCode = followCode
            invitationInbox.followCode = nil
        }
        .confirmationDialog(
            "招待のリンクの腸をフォローしますか", isPresented: invitationBinding, titleVisibility: .visible, presenting: pendingInvitationFollowCode
        ) { followCode in
            Button("フォローする") {
                Task { await followInvitedGut(followCode: followCode) }
            }
            Button("やめる", role: .cancel) {}
        } message: { _ in
            Text("フォローすると その腸の菌の投稿とうんちの知らせが フォロー中に出ます")
        }
        // 閉じた時に、フォローの変化とデータの削除をフォロー中に映すため読み直す。何も変えずに閉じた時は読み直さない (issue #154 の費用の歯止め)。
        // サーバーの返事を待つ間に閉じられ、閉じた後に変化が届いた時は、その時に読み直す
        .sheet(
            isPresented: $isSharingSheetPresented,
            onDismiss: {
                guard isSharingChangedInSheet else { return }
                isSharingChangedInSheet = false
                Task { await reloadFollowing() }
            }
        ) {
            if let server {
                GutSharingSheet(server: server) {
                    if isSharingSheetPresented {
                        isSharingChangedInSheet = true
                    } else if !isSharingChangedInSheet {
                        // 印が立っている時は、閉じる動きの途中で、閉じた時の処理がこれから読み直す
                        Task { await reloadFollowing() }
                    }
                }
            }
        }
        .confirmationDialog("この投稿", isPresented: actionTargetBinding, titleVisibility: .visible, presenting: actionTargetPost) { post in
            Button("通報する", role: .destructive) {
                runAction { server in
                    try await server.reportGut(followCode: post.followCode, postID: post.id)
                    return "通報しました"
                }
            }
            Button("この腸をブロックする", role: .destructive) {
                runAction { server in
                    try await server.blockGut(followCode: post.followCode)
                    // 読み直しを待たずに、ブロックした人の投稿を除き、ブロックする前に始めた受け取りの知らせを出させない
                    followingTimeline.removeGut(followCode: post.followCode)
                    stoolNoticeCenter.invalidateNoticeFetches()
                    return "ブロックしました"
                }
            }
        }
    }

    /// 選んでいる切り替えの投稿を受け取り直す。`isPulled` は利用者が引っ張って更新した時に true で、自分の腸の投稿を足す (フォロー中は AI を呼ばないため、どちらでも同じ)
    private func load(isPulled: Bool) async {
        switch selectedFeed {
        case .mine:
            let today = dayInterval(date: .now, calendar: .current)
            await timeline.load(
                source: gutPostSource,
                request: gutSNSPostRequest(meals: meals, walks: walks, stools: stools, day: today, master: master, tuning: tuningStore.tuning),
                requestDay: today,
                isPulled: isPulled)
        case .following:
            if let server {
                await followingTimeline.load(server: server, noticeCenter: stoolNoticeCenter)
            }
        }
    }

    /// フォロー中を読み直す。サーバーが無ければ何もしない
    private func reloadFollowing() async {
        if let server {
            await followingTimeline.load(server: server, noticeCenter: stoolNoticeCenter)
        }
    }

    /// 利用者がフォローすると決めた、招待のリンクの人をフォローし、フォロー中を出す
    private func followInvitedGut(followCode: String) async {
        guard let server else { return }
        do {
            try await server.followGut(followCode: followCode)
            stoolNoticeCenter.invalidateNoticeFetches()
            actionResultMessage = "招待のリンクの腸をフォローしました"
        } catch KingramServerError.resourceExhausted {
            actionResultMessage = followingLimitReachedMessage
        } catch {
            actionResultMessage = "招待のリンクの腸をフォローできませんでした"
        }
        selectedFeed = .following
        await followingTimeline.load(server: server, noticeCenter: stoolNoticeCenter)
    }

    /// 通報・ブロックの操作を実行し、結果の 1 行を出してフォロー中を読み直す
    private func runAction(operation: @escaping (any KingramServer) async throws -> String) {
        guard let server else { return }
        Task {
            // 1 日の上限 (通報の 20 件) は押し直しても通らないため分けて出す。ほかの失敗 (通信・サーバーの断り) は利用者が直せないため同じ 1 行にする
            do {
                actionResultMessage = try await operation(server)
            } catch KingramServerError.resourceExhausted {
                actionResultMessage = "今日はこれ以上通報できません 明日またお試しください"
            } catch {
                actionResultMessage = "通信できませんでした もう一度お試しください"
            }
            await followingTimeline.load(server: server, noticeCenter: stoolNoticeCenter)
        }
    }

    /// 自分の腸の投稿のために記録の一部を投稿を作るモデルに送るかを聞く画面に出す機能。投稿を作れる時 (`GutPostSource.sendingConsentFeature`) で、
    /// その送り先にまだ答えていない時だけ出す (Private Cloud Compute を使えない端末は送らないため聞かない)。
    /// 答えると `aiConsentStore` の答えが入り、閉じる
    private var gutPostConsentBinding: Binding<AIConsentFeature?> {
        Binding(get: { gutPostSource?.sendingConsentFeature.flatMap { aiConsentStore.answer(feature: $0) == nil ? $0 : nil } }, set: { _ in })
    }

    /// 招待のリンクのフォローの確かめを出しているか。閉じたら持っていた ID を捨てる
    private var invitationBinding: Binding<Bool> {
        Binding(get: { pendingInvitationFollowCode != nil }, set: { isPresented in if !isPresented { pendingInvitationFollowCode = nil } })
    }

    /// 通報・ブロックの選択を出しているか
    private var actionTargetBinding: Binding<Bool> {
        Binding(get: { actionTargetPost != nil }, set: { isPresented in if !isPresented { actionTargetPost = nil } })
    }

    /// 自分の腸の段階ごとの中身。投稿は受け取った順のまま、並べ替えも間引きもせずに並べる
    @ViewBuilder private var mineContent: some View {
        switch timeline.phase {
        case .loading:
            loadingView
        case .failed:
            message(title: "投稿を読み込めませんでした", detail: "下に引っ張ると読み込み直します")
                .accessibilityIdentifier("gut_sns_failed")
        case .loaded(let posts) where posts.isEmpty:
            message(title: "まだ投稿がありません", detail: "下に引っ張ると読み込み直します")
                .accessibilityIdentifier("gut_sns_empty")
        case .loaded(let posts):
            postList(posts: posts) { post, now in
                GutPostRow(
                    authorName: post.author.name, authorHandle: post.author.handle, text: post.text, postedDateTime: post.postedDateTime,
                    bacterium: gutPostAuthorBacterium(author: post.author, master: master), now: now)
            }
        }
    }

    /// フォロー中の段階ごとの中身。誰の腸かの名前は出さず、投稿を長押しすると通報・ブロックを選べる
    @ViewBuilder private var followingContent: some View {
        switch followingTimeline.phase {
        case .loading:
            loadingView
        case .failed:
            message(title: "フォロー中の投稿を読み込めませんでした", detail: "下に引っ張ると読み込み直します")
                .accessibilityIdentifier("gut_sns_following_failed")
        case .loaded(let feed) where feed.posts.isEmpty:
            message(title: "フォロー中の投稿はまだありません", detail: "左上のボタンから ID を入れてフォローできます")
                .accessibilityIdentifier("gut_sns_following_empty")
        case .loaded(let feed):
            postList(
                posts: feed.posts,
                row: { post, now in
                    // @ の後ろは出さない: 誰の腸かを表す値を画面に出さないため (owner の決定「誰の腸かの名前は出さない」)
                    GutPostRow(
                        authorName: post.authorName, authorHandle: nil, text: post.text, postedDateTime: post.postedDateTime,
                        bacterium: master?.bacteria.first { $0.id == post.authorBacteriumID }, now: now)
                },
                onLongPress: { post in actionTargetPost = post })
        }
    }

    /// 最初の答えを待っている間の印
    private var loadingView: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .accessibilityIdentifier("gut_sns_loading")
    }

    /// 投稿を区切り線で並べた一覧。`row` が投稿 1 件と今の時刻から行を作る。`onLongPress` を渡すと、投稿を長押しした時に呼ぶ
    private func postList<Post: Identifiable>(
        posts: [Post], row: @escaping (Post, Date) -> GutPostRow, onLongPress: ((Post) -> Void)? = nil
    ) -> some View {
        let now = Date()
        return VStack(spacing: 0) {
            ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                if index > 0 {
                    Rectangle().fill(Color(.separator)).frame(height: 1)
                }
                row(post, now)
                    .contentShape(Rectangle())
                    .onLongPressGesture {
                        onLongPress?(post)
                    }
            }
        }
        .padding(.horizontal, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    /// 投稿が無い時の、真ん中に置く 2 行の案内
    private func message(title: String, detail: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.primary)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        GutSNSScreen(timeline: GutSNSTimeline())
            .environment(try! TuningStore())
            .environment(InvitationInbox())
            .environment(StoolNoticeCenter(userDefaults: nil))
            .environment(AIConsentStore(userDefaults: nil))
            .environment(GutSharingSettings(userDefaults: nil))
            .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
    }
}
