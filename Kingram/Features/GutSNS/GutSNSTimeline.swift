import Observation

/// 腸内SNS の画面のタイムラインの読み込みの状態。画面を開くたびと、引っ張って更新するたびに `load(from:)` で投稿を受け取り直す。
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

    /// `source` から投稿を受け取り直し、受け取った投稿か失敗に置き換える。
    /// 投稿を出している間の受け取り直しでは `loading` に戻さない (引っ張って更新する時は、iOS の更新の印が読み込み中を表すため)。
    /// `source` が nil (アプリの入口で渡していない) の時は失敗にする。
    func load(from source: (any GutPostSource)?) async {
        guard let source else {
            phase = .failed
            return
        }
        do {
            phase = .loaded(try await source.posts())
        } catch {
            phase = .failed
        }
    }
}
