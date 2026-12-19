import SwiftUI

/// 腸の公開とフォローの画面。名前を入れずに自分の腸を公開・公開をやめる、フォローの ID を選び直す (issue #90)、フォローの ID か招待のリンクを人に渡す、
/// フォローした人にうんちと形を知らせるかを決める (issue #154)、ID を入れてフォローする、フォローをやめる、自分のデータを全部消す (issue #30)。
struct GutSharingSheet: View {
    /// 呼ぶサーバー
    let server: any KingramServer
    /// フォローか公開の状態を変えた時に呼ぶ。この画面を閉じた後に、サーバーの返事が届いて呼ぶこともある (腸内SNS の画面が、変えた時だけフォロー中を読み直すため。issue #154)
    let onSharingChange: () -> Void

    /// 自分の腸の公開の状態。読み終わるまでは nil
    @State private var myPublicGut: MyPublicGut?
    /// 自分の腸の公開の状態を読めなかったか。読めなかった間は、公開のボタンの代わりに読み直すボタンを出す
    @State private var isMyPublicGutLoadFailed = false
    /// フォローしている人のフォローの ID
    @State private var followCodes = FollowCodesList()
    /// 入れているフォローの ID
    @State private var followCodeInput = ""
    /// 自分のフォローの ID にしたい ID として入れている文字
    @State private var myFollowCodeInput = ""
    /// サーバーを呼んでいる途中か
    @State private var isWorking = false
    /// 画面の下に出す、操作の結果の 1 行
    @State private var resultMessage: String?
    /// 自分のデータを全部消すかの確かめを出しているか
    @State private var isDeleteConfirmationPresented = false
    /// 閉じる
    @Environment(\.dismiss) private var dismiss
    /// その日に受け取った自分の腸の投稿。公開の状態を変えたら捨て、次に腸内SNS を開いた時に投稿を作り直させる (作り直す時に公開の投稿にも保存されるため)
    @Environment(\.gutPostCache) private var gutPostCache
    /// フォローした人にうんちと形を知らせるかの設定と、端末が確かめた公開の状態
    @Environment(GutSharingSettings.self) private var gutSharingSettings
    /// フォローしている人の数を覚え、フォローを変えた時に古い受け取りを捨てるもの
    @Environment(StoolNoticeCenter.self) private var stoolNoticeCenter

    /// 公開・フォロー・データの削除の 3 つの区切り
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let followCode = myPublicGut?.followCode {
                        LabeledContent("フォローの ID") {
                            Text(followCode)
                                .monospaced()
                                .textSelection(.enabled)
                                .accessibilityIdentifier("gut_sharing_my_follow_code")
                        }
                        if let invitationURL = followInvitationURL(followCode: followCode) {
                            ShareLink(item: invitationURL, message: Text("きんぐらむで私の腸をフォローしてね\nID: \(followCode)")) {
                                Label("招待のリンクを送る", systemImage: "square.and.arrow.up")
                            }
                            .accessibilityIdentifier("gut_sharing_share_link")
                        }
                        TextField("新しい ID (英大文字と数字 4〜12 文字)", text: $myFollowCodeInput)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .monospaced()
                            .accessibilityIdentifier("gut_sharing_my_follow_code_input")
                        Button("ID を変える") {
                            let newFollowCode = myFollowCodeInput.uppercased().filter { !$0.isWhitespace }
                            run {
                                myPublicGut = try await server.changeFollowCode(followCode: newFollowCode)
                                myFollowCodeInput = ""
                                return "ID を変えました"
                            }
                        }
                        .disabled(!isFollowCodeShape(followCode: myFollowCodeInput.uppercased().filter { !$0.isWhitespace }))
                        .accessibilityIdentifier("gut_sharing_change_follow_code")
                        Button("公開をやめる", role: .destructive) {
                            run {
                                try await server.unpublishGut()
                                gutPostCache?.clear()
                                myPublicGut = MyPublicGut(followCode: nil)
                                gutSharingSettings.recordPublished(isPublished: false)
                                onSharingChange()
                                return "公開をやめました"
                            }
                        }
                        .accessibilityIdentifier("gut_sharing_unpublish")
                    } else if isMyPublicGutLoadFailed {
                        // 読み直しの間は isWorking で画面の操作を止める: 2 回押して、遅れて返った古い公開の状態が間の公開の結果を上書きしないため
                        Button("公開の状態を読み直す") {
                            isWorking = true
                            resultMessage = nil
                            Task {
                                await loadMyPublicGut()
                                isWorking = false
                            }
                        }
                        .accessibilityIdentifier("gut_sharing_reload_my_public_gut")
                    } else {
                        Button("腸を公開する") {
                            run {
                                myPublicGut = try await server.publishGut()
                                gutPostCache?.clear()
                                gutSharingSettings.recordPublished(isPublished: true)
                                onSharingChange()
                                return "公開しました"
                            }
                        }
                        .disabled(myPublicGut == nil)
                        .accessibilityIdentifier("gut_sharing_publish")
                    }
                } header: {
                    Text("自分の腸を公開する")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("名前は出しません\nほかの人に見えるのは 菌の投稿 と 知らせると決めた時の うんちがあったこと 旅立った菌の数 うんちの形 だけです\n食べたものの一覧 と 実感 は見えません")
                            .accessibilityIdentifier("gut_sharing_visibility")
                        if myPublicGut?.followCode != nil {
                            Text("ID はほかの人が使っていなければ選べます\n前の ID と招待のリンクも 公開をやめるまでは使えます")
                        }
                    }
                }

                if myPublicGut?.followCode != nil {
                    Section {
                        Toggle("フォローした人にうんちを知らせる", isOn: stoolNoticeBinding)
                            .accessibilityIdentifier("gut_sharing_stool_notice_toggle")
                        Toggle("うんちの形も知らせる", isOn: stoolFormNoticeBinding)
                            .disabled(!gutSharingSettings.isStoolNoticeEnabled)
                            .accessibilityIdentifier("gut_sharing_stool_form_notice_toggle")
                    } header: {
                        Text("うんちの知らせ")
                    } footer: {
                        Text("知らせると うんちがあったことと 旅立った菌の数が フォローした人に届きます\n形も知らせると 形ごとの絵文字が フォローした人の画面に降ります")
                    }
                }

                Section("ID を入れてフォローする") {
                    TextField("フォローの ID", text: $followCodeInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .monospaced()
                        .accessibilityIdentifier("gut_sharing_follow_code_input")
                    Button("フォローする") {
                        let followCode = followCodeInput.uppercased().filter { !$0.isWhitespace }
                        run {
                            do {
                                try await server.followGut(followCode: followCode)
                            } catch KingramServerError.resourceExhausted {
                                return followingLimitReachedMessage
                            }
                            followCodeInput = ""
                            stoolNoticeCenter.invalidateNoticeFetches()
                            onSharingChange()
                            await reloadFollowing()
                            return "フォローしました"
                        }
                    }
                    .disabled(followCodeInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("gut_sharing_follow")
                }

                if !followCodes.followCodes.isEmpty {
                    Section("フォロー中") {
                        ForEach(followCodes.followCodes, id: \.self) { followCode in
                            HStack {
                                Text(followCode)
                                    .monospaced()
                                Spacer()
                                Button("フォローをやめる") {
                                    run {
                                        try await server.unfollowGut(followCode: followCode)
                                        stoolNoticeCenter.invalidateNoticeFetches()
                                        onSharingChange()
                                        await reloadFollowing()
                                        return "フォローをやめました"
                                    }
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("gut_sharing_unfollow_\(followCode)")
                            }
                        }
                    }
                }

                Section {
                    Button("自分のデータを全部消す", role: .destructive) {
                        isDeleteConfirmationPresented = true
                    }
                    // 公開の状態を読み終えるまで押せなくする (読み込みの途中に消すと、後から返った古い公開の状態で消した後の画面を上書きするため)
                    .disabled(myPublicGut == nil)
                    .accessibilityIdentifier("gut_sharing_delete_my_data")
                } footer: {
                    Text("サーバーにある 公開の投稿 うんちの知らせ フォロー ブロック を消します\n端末の記録は消えません")
                }
            }
            // 操作の結果は、押した場所が一覧のどこでも見えるように画面の下に重ねる (ID を選び直す欄を足して一覧が長くなり、一覧の末尾では画面の外に出るため)
            .safeAreaInset(edge: .bottom) {
                if let resultMessage {
                    Text(resultMessage)
                        .foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.bar)
                        .accessibilityIdentifier("gut_sharing_result")
                }
            }
            .disabled(isWorking)
            .navigationTitle("腸の公開とフォロー")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .confirmationDialog("自分のデータを全部消しますか", isPresented: $isDeleteConfirmationPresented, titleVisibility: .visible) {
                Button("全部消す", role: .destructive) {
                    run {
                        try await server.deleteMyData()
                        gutPostCache?.clear()
                        myPublicGut = MyPublicGut(followCode: nil)
                        followCodes.clear()
                        gutSharingSettings.recordPublished(isPublished: false)
                        stoolNoticeCenter.invalidateNoticeFetches()
                        stoolNoticeCenter.recordFollowingCount(followingCount: 0, fetchNumber: stoolNoticeCenter.noticeFetchNumber)
                        onSharingChange()
                        return "サーバーのデータを全部消しました"
                    }
                }
            }
            .task {
                await loadMyPublicGut()
                await reloadFollowing()
            }
        }
        .tint(Palette.green)
    }

    /// 自分の腸の公開の状態を読む。読めなかった時は、読めなかったことを結果の 1 行に出し、読み直すボタンを出す
    private func loadMyPublicGut() async {
        do {
            let loadedPublicGut = try await server.fetchMyPublicGut()
            myPublicGut = loadedPublicGut
            gutSharingSettings.recordPublished(isPublished: loadedPublicGut.followCode != nil)
            isMyPublicGutLoadFailed = false
        } catch {
            isMyPublicGutLoadFailed = true
            resultMessage = "公開の状態を読めませんでした もう一度お試しください"
        }
    }

    /// フォローしている人のフォローの ID を読み直す
    private func reloadFollowing() async {
        await followCodes.reload(server: server, noticeCenter: stoolNoticeCenter)
    }

    /// フォローした人にうんちを知らせるかの切り替え
    private var stoolNoticeBinding: Binding<Bool> {
        Binding(get: { gutSharingSettings.isStoolNoticeEnabled }, set: { gutSharingSettings.setStoolNoticeEnabled(isEnabled: $0) })
    }

    /// うんちの形も知らせるかの切り替え
    private var stoolFormNoticeBinding: Binding<Bool> {
        Binding(get: { gutSharingSettings.isStoolFormNoticeEnabled }, set: { gutSharingSettings.setStoolFormNoticeEnabled(isEnabled: $0) })
    }

    /// `operation` を実行し、返した文か失敗の文を結果の 1 行に出す。実行の途中は画面を押せなくする
    private func run(operation: @escaping () async throws -> String) {
        isWorking = true
        Task {
            do {
                resultMessage = try await operation()
            } catch KingramServerError.notFound {
                resultMessage = "その ID の腸は見つかりませんでした"
            } catch KingramServerError.invalidArgument {
                resultMessage = "ID を確かめてください (自分の ID とブロックした腸はフォローできません)"
            } catch KingramServerError.alreadyExists {
                resultMessage = "その ID はほかの人が使っています"
            } catch KingramServerError.resourceExhausted {
                resultMessage = "ID を変えられる回数を使い切りました 公開し直すと また変えられます"
            } catch {
                resultMessage = "通信できませんでした もう一度お試しください"
            }
            isWorking = false
        }
    }
}
