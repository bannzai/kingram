import Observation

/// 腸の公開とフォローの画面に並べる、フォローしている人のフォローの ID の一覧。
/// 読み直しが重なった時は、一番新しく始めた読み直しの答えだけを出す (先に始めた読み直しの答えが後から返っても、後の答えや、データを消した後の空の一覧を上書きしない)。
@Observable final class FollowCodesList {
    /// フォローしている人のフォローの ID
    private(set) var followCodes: [String] = []
    /// 最後に始めた読み直しか、最後に空にした時の番号
    private var latestNumber = 0

    /// `server` から読み直す。読めなかった時と、途中で次の読み直しか `clear()` があった時は何も変えない
    func reload(server: any KingramServer) async {
        latestNumber += 1
        let reloadNumber = latestNumber
        let feed = try? await server.fetchFollowingFeed()
        guard reloadNumber == latestNumber, let feed else { return }
        followCodes = feed.followCodes
    }

    /// 一覧を空にする (自分のデータを全部消した時)。途中の読み直しの答えも捨てる
    func clear() {
        latestNumber += 1
        followCodes = []
    }
}
