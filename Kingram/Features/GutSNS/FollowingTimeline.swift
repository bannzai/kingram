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

    /// `server` からフォロー中の投稿と知らせを受け取り直す。受け取った知らせのうちまだ出していないものを `noticeCenter` に出させる。
    /// 受け取り直す間は前に受け取ったものを出したままにする
    func load(server: any KingramServer, noticeCenter: StoolNoticeCenter) async {
        guard let feed = try? await server.fetchFollowingFeed() else {
            if case .loaded = phase { return }
            phase = .failed
            return
        }
        phase = .loaded(feed)
        noticeCenter.present(notices: feed.stoolNotices)
    }
}
