import Observation

/// 腸の公開とフォローの画面に並べる、フォローしている人のフォローの ID の一覧。
/// 読み直しが重なった時は、一番新しく始めた読み直しの答えだけを出す (先に始めた読み直しの答えが後から返っても、後の答えや、データを消した後の空の一覧を上書きしない)。
@Observable final class FollowCodesList {
    /// フォローしている人のフォローの ID
    private(set) var followCodes: [String] = []
    /// 最後に始めた読み直しか、最後に空にした時の番号
    private var latestNumber = 0

    /// `server` から読み直し、フォローしている人の数を `noticeCenter` に覚えさせる。投稿は要らないため、知らせだけの受け取りで読む (issue #154)。
    /// 読めなかった時と、途中で次の読み直しか `clear()` があった時は何も変えない
    func reload(server: any KingramServer, noticeCenter: StoolNoticeCenter) async {
        latestNumber += 1
        let reloadNumber = latestNumber
        let noticeFetchNumber = noticeCenter.noticeFetchNumber
        let notices = try? await server.fetchFollowingStoolNotices()
        guard reloadNumber == latestNumber, let notices else { return }
        followCodes = notices.followCodes
        noticeCenter.recordFollowingCount(followingCount: notices.followCodes.count, fetchNumber: noticeFetchNumber)
    }

    /// 一覧を空にする (自分のデータを全部消した時)。途中の読み直しの答えも捨てる
    func clear() {
        latestNumber += 1
        followCodes = []
    }
}
