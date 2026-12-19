import Observation

/// 腸内SNS の「フォロー中」の読み込みの状態。開くたびと引っ張るたびに `load(server:noticeCenter:)` で受け取り直す。
@Observable final class FollowingTimeline {
    /// 読み込みの段階
    enum Phase: Equatable {
        /// 最初の答えを待っている
        case loading
        /// 受け取ったもの
        case loaded(FollowingFeed)
        /// 受け取れなかった
        case failed
    }

    /// 今の段階
    private(set) var phase: Phase = .loading
    /// 最後に始めた `load(server:noticeCenter:)` の番号。後から始めた受け取り (ブロック・フォローの後の読み直し) の結果を、先に始めた受け取りの結果で上書きしないために使う
    private var latestLoadNumber = 0

    /// `server` からフォロー中の投稿と知らせを受け取り直す。受け取った知らせのうちまだ出していないものを `noticeCenter` に出させ、フォローしている人の数を覚えさせる
    /// (受け取りの途中でフォローの状態を変えた時は出させず覚えさせない。`StoolNoticeCenter.invalidateNoticeFetches()`)。
    /// 受け取り直す間は前に受け取ったものを出したままにし、失敗した時も前に受け取ったものがあればそれを出したままにする。
    /// 受け取りの途中で次の `load(server:noticeCenter:)` が始まった時は、この呼び出しの結果を捨てる
    func load(server: any KingramServer, noticeCenter: StoolNoticeCenter) async {
        latestLoadNumber += 1
        let loadNumber = latestLoadNumber
        let noticeFetchNumber = noticeCenter.noticeFetchNumber
        let feed = try? await server.fetchFollowingFeed()
        guard loadNumber == latestLoadNumber else { return }
        guard let feed else {
            if case .loaded = phase { return }
            phase = .failed
            return
        }
        phase = .loaded(feed)
        noticeCenter.recordFollowingCount(followingCount: feed.followCodes.count, fetchNumber: noticeFetchNumber)
        noticeCenter.present(notices: feed.stoolNotices, fetchNumber: noticeFetchNumber, now: .now)
    }

    /// 受け取ったものから、フォローの ID が `followCode` の人の投稿と ID を除く。ブロックした時に呼ぶ
    /// (ブロックの後の読み直しが失敗しても、前に受け取ったブロックした人の投稿を出したままにしないため)。受け取っていない時は何もしない
    func removeGut(followCode: String) {
        guard case .loaded(let feed) = phase else { return }
        phase = .loaded(
            FollowingFeed(
                followCodes: feed.followCodes.filter { $0 != followCode },
                posts: feed.posts.filter { $0.followCode != followCode },
                stoolNotices: feed.stoolNotices))
    }
}
