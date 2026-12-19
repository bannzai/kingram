#if DEBUG
    import Foundation

    /// UI テストがサーバーを呼ばずに画面を確かめるための `KingramServer`。DEBUG ビルドだけにある。
    /// 起動引数で答え方を決める (`makeUITestKingramServerIfRequested()`)。公開・フォロー・ブロックの状態はアプリを閉じるまでメモリに持つ。
    final class UITestKingramServer: KingramServer {
        /// AI を使う操作 (開発者メニューで Claude の道を選んだ時の投稿の生成) の答え方
        enum AIAnswerMode {
            /// 決まった答えを返す
            case answer
            /// 上限に達した答えを返す
            case limitReached
            /// 通信に失敗する。自分の腸の公開の状態を読む操作も、1 回目だけ失敗する (読めなかった後に読み直せることを UI テストで確かめるため)
            case failing
        }

        /// 通信の失敗
        struct Failure: Error {}

        /// 投稿の生成が返す投稿の本文
        static let generatedPostText = "AI が作った 今日の投稿"
        /// 自分の腸を公開した時のフォローの ID
        static let myFollowCode = "MYGUT234"
        /// フォローできる人のフォローの ID
        static let friendFollowCode = "FRND2345"
        /// 変えようとすると、1 回の公開で ID を変えられる回数を使い切ったとして断られるフォローの ID
        static let exhaustedFollowCode = "FULL2345"
        /// フォローしようとすると、フォローできる人の数の上限までもうフォローしているとして断られるフォローの ID (issue #154)
        static let followingLimitFollowCode = "LIMT2345"
        /// フォローできる人の投稿の ID。Functions と同じく小文字の UUID の文字列
        static let friendPostID = "6f9619ff-8b86-d011-b42d-00c04fc964ff"
        /// フォローできる人の投稿の本文
        static let friendPostText = "フォロー先の菌の 投稿"

        /// AI を使う操作の答え方
        private let aiAnswerMode: AIAnswerMode
        /// フォローできる人の投稿にする下書き。空の時は `friendPostText` の 1 件にする。
        /// 録った Private Cloud Compute の下書きを渡すと、フォロー中の画面をその文で確かめられる (`UITestRecordedGutPostWriter`)
        private let friendPostDrafts: [GutPostDraft]
        /// 自分の腸を公開しているか
        private var isPublished = false
        /// 公開中の自分のフォローの ID。公開した時は `myFollowCode` で、ID を変えると変わる
        private var currentFollowCode = UITestKingramServer.myFollowCode
        /// フォローしているか
        private var isFollowingFriend = false
        /// ブロックしているか
        private var isFriendBlocked = false
        /// 次のフォロー中の受け取りを失敗させるか。ブロックした時に立てる (ブロックの後の読み直しが失敗しても、ブロックした人の投稿を出さないことを UI テストで確かめるため)
        private var failsNextFollowingFeed = false
        /// 自分の腸の公開の状態を読む操作を、あと何回失敗させるか
        private var fetchMyPublicGutFailureCount: Int
        /// フォローできる人のうんちの知らせの ID。開くたびに同じ知らせを返す (アプリが 2 回出さないことを確かめるため)
        private let friendStoolNoticeID = "notice-1"
        /// 通報した回数。2 回目からは 1 日の上限に達したとして断る (1 回: 通報できた時と上限の時の両方の表示を、1 回の起動で確かめるため。issue #154)
        private var reportCount = 0

        /// `aiAnswerMode` の答え方と、フォローできる人の投稿 `friendPostDrafts` で作る。class には memberwise init が無いため書く (状態を持つため class にしている)
        init(aiAnswerMode: AIAnswerMode, friendPostDrafts: [GutPostDraft]) {
            self.aiAnswerMode = aiAnswerMode
            self.friendPostDrafts = friendPostDrafts
            // 1 回: 読めなかった時の表示と、読み直して読めた時の表示の両方を 1 回の起動で確かめるため
            fetchMyPublicGutFailureCount = aiAnswerMode == .failing ? 1 : 0
        }

        #if DEVELOPER_MENU
            /// 答え方に従って、決まった投稿 1 件・上限・失敗を返す。その日の 2 回目からは、本文の後ろに何回目かを付ける (引っ張って更新で足されたことを UI テストで見分けるため)
            func generateGutPosts(request: GutPostRequest, previousGenerationCount: Int) async throws -> GutPostAnswer {
                switch aiAnswerMode {
                case .answer:
                    return .posts([
                        GutPost(
                            id: UUID(),
                            author: GutPostAuthor(name: "ビフィズス菌@意識高い系", handle: "bifido", bacteriumID: nil),
                            text: Self.generatedPostText + (previousGenerationCount == 0 ? "" : " \(previousGenerationCount + 1) 回目"),
                            postedDateTime: Date())
                    ])
                case .limitReached: return .limitReached
                case .failing: throw Failure()
                }
            }
        #endif

        /// 受け取った投稿の数を返す。失敗する答え方の時は失敗する (UI テストは送ったかを画面で見ず、送る条件は単体テストが確かめる)
        func submitGutPosts(posts: [GutPostDraft]) async throws -> Int {
            if aiAnswerMode == .failing { throw Failure() }
            return posts.count
        }

        /// 公開していれば自分のフォローの ID を返す。失敗させる回数が残っていれば失敗する
        func fetchMyPublicGut() async throws -> MyPublicGut {
            if fetchMyPublicGutFailureCount > 0 {
                fetchMyPublicGutFailureCount -= 1
                throw Failure()
            }
            return MyPublicGut(followCode: isPublished ? currentFollowCode : nil)
        }

        /// 公開して、自分のフォローの ID を返す
        func publishGut() async throws -> MyPublicGut {
            isPublished = true
            currentFollowCode = Self.myFollowCode
            return MyPublicGut(followCode: currentFollowCode)
        }

        /// フォローできる人の ID は使われているとして断り、`exhaustedFollowCode` は変えられる回数を使い切ったとして断り、ほかの ID は大文字にそろえて今の ID にする
        func changeFollowCode(followCode: String) async throws -> MyPublicGut {
            guard followCode.uppercased() != Self.friendFollowCode else { throw KingramServerError.alreadyExists }
            guard followCode.uppercased() != Self.exhaustedFollowCode else { throw KingramServerError.resourceExhausted }
            currentFollowCode = followCode.uppercased()
            return MyPublicGut(followCode: currentFollowCode)
        }

        /// 公開をやめる
        func unpublishGut() async throws {
            isPublished = false
        }

        /// 何もしない (知らせはほかの人の端末に出るため、この端末の画面には関わらない)
        func noticeStool(departedCount: Int, form: StoolForm?) async throws {}

        /// フォローできる人の ID ならフォローし、`followingLimitFollowCode` はフォローできる人の数の上限として断り、ほかの ID は見つからないとして断る
        func followGut(followCode: String) async throws {
            // 本物の通信と同じく、呼んだ task が取り消されていたら失敗する (取り消された task でフォローしていないかを UI テストで拾うため)
            try Task.checkCancellation()
            guard followCode != Self.followingLimitFollowCode else { throw KingramServerError.resourceExhausted }
            guard followCode == Self.friendFollowCode else { throw KingramServerError.notFound }
            isFollowingFriend = true
        }

        /// フォローをやめる
        func unfollowGut(followCode: String) async throws {
            isFollowingFriend = false
        }

        /// ブロックして、フォローもやめる
        func blockGut(followCode: String) async throws {
            isFriendBlocked = true
            isFollowingFriend = false
            failsNextFollowingFeed = true
        }

        /// 1 回目は何もしない (通報は利用者が読めないため)。2 回目からは 1 日の上限に達したとして断る
        func reportGut(followCode: String, postID: String) async throws {
            reportCount += 1
            guard reportCount == 1 else { throw KingramServerError.resourceExhausted }
        }

        /// フォローしていてブロックしていなければ、その人の投稿 1 件と知らせ 1 件を返す
        func fetchFollowingFeed() async throws -> FollowingFeed {
            if failsNextFollowingFeed {
                failsNextFollowingFeed = false
                throw Failure()
            }
            guard isFollowingFriend, !isFriendBlocked else { return FollowingFeed(followCodes: [], posts: [], stoolNotices: []) }
            return FollowingFeed(
                followCodes: [Self.friendFollowCode],
                posts: friendPostDrafts.isEmpty
                    ? [
                        FollowingFeed.Post(
                            id: Self.friendPostID, followCode: Self.friendFollowCode, authorName: "乳酸菌@フォロー先",
                            authorBacteriumID: "bacterium:unknown", text: Self.friendPostText, postedDateTime: Date())
                    ]
                    : friendPostDrafts.enumerated().map { offset, draft in
                        FollowingFeed.Post(
                            id: "recorded-\(offset)", followCode: Self.friendFollowCode, authorName: draft.authorName,
                            authorBacteriumID: draft.authorBacteriumID, text: draft.text,
                            // 7 分おき: 並んだ投稿の時刻の表示を 1 件ずつ変えて、タイムラインらしく見せるため
                            postedDateTime: Date().addingTimeInterval(-Double(offset) * 7 * 60))
                    },
                stoolNotices: [friendStoolNotice])
        }

        /// フォロー中の受け取りから投稿を除いた、フォローの ID と知らせを返す (受け取りの失敗も同じにする)
        func fetchFollowingStoolNotices() async throws -> FollowingStoolNotices {
            let feed = try await fetchFollowingFeed()
            return FollowingStoolNotices(followCodes: feed.followCodes, stoolNotices: feed.stoolNotices)
        }

        /// フォローできる人のうんちの知らせ。その人が形も知らせる設定にしているとして、バナナの形を持たせる (フォローした側の絵文字の雨を UI テストで確かめるため。issue #154)
        private var friendStoolNotice: FollowingFeed.StoolNotice {
            FollowingFeed.StoolNotice(id: friendStoolNoticeID, departedCount: 5, noticedDateTime: Date(), form: .banana)
        }

        /// 全部の状態を初めに戻す
        func deleteMyData() async throws {
            isPublished = false
            isFollowingFriend = false
            isFriendBlocked = false
        }
    }
#endif
