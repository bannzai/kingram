import Observation

/// 腸内SNS の画面のタイムラインの読み込みの状態。画面を開くたびと、引っ張って更新するたびに `load(source:request:isPulled:)` で投稿を受け取り直す。
@Observable final class GutSNSTimeline {
    /// 読み込みの段階
    enum Phase {
        /// 画面を開いて最初の投稿を待っている
        case loading
        /// 受け取った投稿。受け取った順のまま並べる
        case loaded([GutPost])
        /// 投稿を受け取れなかった
        case failed
    }

    /// 今の段階
    private(set) var phase: Phase = .loading
    /// 最後に始めた `load(source:request:isPulled:)` の番号。結果を出す時に、後から始めた受け取りがあるかを確かめるために使う
    private var latestLoadNumber = 0
    /// 最後に始めた `load(source:request:isPulled:)` の `source` が、その日の投稿の全部を返すか (`GutPostSource.returnsAllPostsOfDay`)。`source` が無い時は false
    // false: まだ受け取りを始めていない時は、その日の投稿の全部を持つ受け取りが無いため
    private var latestSourceReturnsAllPostsOfDay = false

    /// その日の記録 `request` をもとに `source` から投稿を受け取り直し、受け取った投稿か失敗に置き換える。`isPulled` は利用者が引っ張って更新した時に true で、`source` にそのまま渡す。
    /// 投稿を出している間の受け取り直しでは `loading` に戻さない (引っ張って更新する時は、iOS の更新の印が読み込み中を表すため)。
    /// 受け取りの途中で次の `load(source:request:isPulled:)` が始まった時は、この呼び出しの結果を捨てる (古い結果を出さないため)。
    /// この呼び出しと最後に始めた呼び出しの `source` が両方ともその日の投稿の全部を返す (`GutPostSource.returnsAllPostsOfDay`) なら、受け取った投稿に今出していない投稿がある時だけは捨てずに出す
    /// (捨てると、足した投稿や、見本の代わりに受け取った投稿が画面に出ないため。今出している投稿だけの時は、後から始めた受け取りが足した投稿の無い、先に読んだ一覧のため。issue #114)。
    /// `source` が nil (アプリの入口で渡していない) の時は失敗にする。
    func load(source: (any GutPostSource)?, request: GutPostRequest, isPulled: Bool) async {
        latestLoadNumber += 1
        let loadNumber = latestLoadNumber
        // false: source が無い時は失敗を出し、先に始めた受け取りの投稿で失敗の表示を隠さないため
        latestSourceReturnsAllPostsOfDay = source?.returnsAllPostsOfDay ?? false
        guard let source else {
            phase = .failed
            return
        }
        let receivedPosts = try? await source.posts(request: request, isPulled: isPulled)
        guard
            loadNumber == latestLoadNumber
                || (source.returnsAllPostsOfDay && latestSourceReturnsAllPostsOfDay
                    && receivedPosts.map { hasPostsNotShown(receivedPosts: $0) } == true)
        else { return }
        phase = receivedPosts.map(Phase.loaded) ?? .failed
    }

    /// `receivedPosts` に、今出している投稿 (`phase` が `loaded` の時の投稿) に無い ID の投稿があるかを返す。投稿を出していない時 (`loading`・`failed`) は true
    private func hasPostsNotShown(receivedPosts: [GutPost]) -> Bool {
        guard case .loaded(let shownPosts) = phase else { return true }
        return !Set(receivedPosts.map(\.id)).isSubset(of: shownPosts.map(\.id))
    }
}
