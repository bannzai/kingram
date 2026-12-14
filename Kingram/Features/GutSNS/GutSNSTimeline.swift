import Foundation
import Observation

/// 腸内SNS の自分の腸のタイムラインの読み込みの状態。アプリの入口の画面 (`ContentView`) が 1 つだけ持ち、腸内SNS のタブを開く前から残す。
/// 記録を足してその日の依頼が変わった時に `prefetch(source:request:requestDay:delay:now:)` で先に受け取っておき、画面を開くたびと引っ張って更新するたびに `load(source:request:)` で受け取り直す。
@Observable final class GutSNSTimeline {
    /// 読み込みの段階
    enum Phase {
        /// 最初の投稿を待っている
        case loading
        /// 受け取った投稿。受け取った順のまま並べる
        case loaded([GutPost])
        /// 投稿を受け取れなかった
        case failed
    }

    /// 今の段階
    private(set) var phase: Phase = .loading
    /// 最後に始めた `load(source:request:)` の番号。後から始めた受け取りの結果を、先に始めた受け取りの結果で上書きしないために使う
    private(set) var latestLoadNumber = 0
    /// 最後に始めた `load(source:request:)` の依頼。まだ始めていない時は nil
    private var latestRequest: GutPostRequest?
    /// 受け取りの途中の依頼と、その受け取り。同じ依頼の受け取りが重なった時 (記録の後の先読みの途中に画面を開いた時) に、`source` を 2 回呼ばずにこの受け取りの答えを待つ。
    /// 受け取りは呼んだ側の取り消しで止めない (サーバーが答えた投稿は `ServerGutPostSource` が端末に置き、次に開いた時に使うため)
    private var inFlightReceiving: (request: GutPostRequest, task: Task<[GutPost]?, Never>)?

    /// その日の記録 `request` をもとに `source` から投稿を受け取り直し、受け取った投稿か失敗に置き換える。
    /// 同じ `request` の受け取りが途中の時は、`source` を呼ばずにその受け取りの答えを使う。
    /// 投稿を出している間の受け取り直しでは `loading` に戻さない (引っ張って更新する時は、iOS の更新の印が読み込み中を表すため)。
    /// 受け取りの途中で次の `load(source:request:)` が始まった時は、この呼び出しの結果を捨てる (画面を開いた時の受け取りと引っ張って更新が重なった時に、古い結果を出さないため)。
    /// `source` が nil (アプリの入口で渡していない) の時は失敗にする。
    func load(source: (any GutPostSource)?, request: GutPostRequest) async {
        latestLoadNumber += 1
        latestRequest = request
        let loadNumber = latestLoadNumber
        guard let source else {
            phase = .failed
            return
        }
        let receiving: Task<[GutPost]?, Never>
        if let inFlightReceiving, inFlightReceiving.request == request {
            receiving = inFlightReceiving.task
        } else {
            receiving = Task { try? await source.posts(request: request) }
            inFlightReceiving = (request: request, task: receiving)
        }
        let receivedPosts = await receiving.value
        if inFlightReceiving?.task == receiving {
            inFlightReceiving = nil
        }
        guard loadNumber == latestLoadNumber else { return }
        phase = receivedPosts.map(Phase.loaded) ?? .failed
    }

    /// `latestLoadNumber` が `loadNumber` だった時より後に、`request` の `load(source:request:)` が始まったかを返す。
    /// 番号も見るのは、それより前に同じ依頼を受け取っていたこと (記録を消して同じものを足し直した時) と見分けるため
    func hasStartedLoading(request: GutPostRequest, after loadNumber: Int) -> Bool {
        latestLoadNumber != loadNumber && latestRequest == request
    }

    /// `delay` 待ってから `load(source:request:)` で `request` の投稿を受け取る。記録が変わった時に、腸内SNS の画面を開く前に呼ぶ。
    /// `requestDay` は `request` を作った日の区間。
    /// 待つ間に取り消された時 (続けて記録が変わり、次の先読みに置き換わった時) は受け取らない。続けて入った記録をまとめて 1 回の受け取りにするため。
    /// 待つ間に同じ依頼の `load(source:request:)` が始まった時 (腸内SNS を開いた時) も受け取らない。その受け取りが終わった後にもう一度受け取ると、
    /// 上限や通信の失敗で出した見本の投稿が、読んでいる途中で別の見本に入れ替わるため。
    /// 待った後の今 (`now()`) が `requestDay` の外の時 (待つ間に日付が変わった時) も受け取らない。`source` は呼んだ時の日の投稿として受け取って端末に置くため、前の日の記録を次の日の投稿にしないため
    func prefetch(source: (any GutPostSource)?, request: GutPostRequest, requestDay: DateInterval, delay: Duration, now: () -> Date) async {
        let loadNumberBeforeDelay = latestLoadNumber
        do {
            try await Task.sleep(for: delay)
        } catch {
            return
        }
        guard !hasStartedLoading(request: request, after: loadNumberBeforeDelay) else { return }
        let nowAfterDelay = now()
        guard requestDay.start <= nowAfterDelay, nowAfterDelay < requestDay.end else { return }
        await load(source: source, request: request)
    }
}
