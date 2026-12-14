#if DEBUG
    import Foundation

    /// UI テストがサーバーを呼ばずに画面を確かめるための `KingramServer`。DEBUG ビルドだけにある。
    /// 起動引数で答え方を決める (`makeUITestKingramServerIfRequested()`)。公開・フォロー・ブロックの状態はアプリを閉じるまでメモリに持つ。
    final class UITestKingramServer: KingramServer {
        /// AI を使う 2 つの操作 (写真の解析・投稿の生成) の答え方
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

        /// 写真の解析が返す食材 (同梱の Master.json のごぼうと納豆)
        static let mealPhotoFoodIDs = ["food:mext-8-2023:06084", "food:mext-8-2023:04046"]
        /// 投稿の生成が返す投稿の本文
        static let generatedPostText = "AI が作った 今日の投稿"
        /// 自分の腸を公開した時のフォローの ID
        static let myFollowCode = "MYGUT234"
        /// フォローできる人のフォローの ID
        static let friendFollowCode = "FRND2345"
        /// 変えようとすると、1 回の公開で ID を変えられる回数を使い切ったとして断られるフォローの ID
        static let exhaustedFollowCode = "FULL2345"
        /// フォローできる人の投稿の ID。Functions と同じく小文字の UUID の文字列
        static let friendPostID = "6f9619ff-8b86-d011-b42d-00c04fc964ff"
        /// フォローできる人の投稿の本文
        static let friendPostText = "フォロー先の菌の 投稿"

        /// AI を使う操作の答え方
        private let aiAnswerMode: AIAnswerMode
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
        /// フォローできる人のお通じの知らせの ID。開くたびに同じ知らせを返す (アプリが 2 回出さないことを確かめるため)
        private let friendStoolNoticeID = "notice-1"

        /// `aiAnswerMode` の答え方で作る。class には memberwise init が無いため書く (状態を持つため class にしている)
        init(aiAnswerMode: AIAnswerMode) {
            self.aiAnswerMode = aiAnswerMode
            // 1 回: 読めなかった時の表示と、読み直して読めた時の表示の両方を 1 回の起動で確かめるため
            fetchMyPublicGutFailureCount = aiAnswerMode == .failing ? 1 : 0
        }

        /// 答え方に従って、決まった食材・上限・失敗を返す
        func analyzeMealPhoto(jpegData: Data) async throws -> MealPhotoAnswer {
            switch aiAnswerMode {
            case .answer: return .foodIDs(Self.mealPhotoFoodIDs)
            case .limitReached: return .limitReached
            case .failing: throw Failure()
            }
        }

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
        func noticeStool(departedCount: Int) async throws {}

        /// フォローできる人の ID ならフォローし、ほかの ID は見つからないとして断る
        func followGut(followCode: String) async throws {
            // 本物の通信と同じく、呼んだ task が取り消されていたら失敗する (取り消された task でフォローしていないかを UI テストで拾うため)
            try Task.checkCancellation()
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

        /// 何もしない (通報は利用者が読めないため)
        func reportGut(followCode: String, postID: String) async throws {}

        /// フォローしていてブロックしていなければ、その人の投稿 1 件と知らせ 1 件を返す
        func fetchFollowingFeed() async throws -> FollowingFeed {
            if failsNextFollowingFeed {
                failsNextFollowingFeed = false
                throw Failure()
            }
            guard isFollowingFriend, !isFriendBlocked else { return FollowingFeed(followCodes: [], posts: [], stoolNotices: []) }
            return FollowingFeed(
                followCodes: [Self.friendFollowCode],
                posts: [
                    FollowingFeed.Post(
                        id: Self.friendPostID, followCode: Self.friendFollowCode, authorName: "乳酸菌@フォロー先",
                        authorBacteriumID: "bacterium:unknown", text: Self.friendPostText, postedDateTime: Date())
                ],
                stoolNotices: [FollowingFeed.StoolNotice(id: friendStoolNoticeID, departedCount: 5, noticedDateTime: Date())])
        }

        /// 全部の状態を初めに戻す
        func deleteMyData() async throws {
            isPublished = false
            isFollowingFriend = false
            isFriendBlocked = false
        }
    }
#endif
