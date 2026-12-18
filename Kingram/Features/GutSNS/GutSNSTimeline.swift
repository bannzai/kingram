import Foundation
import Observation

/// 腸内SNS の自分の腸のタイムラインの読み込みの状態。アプリの入口の画面 (`ContentView`) が 1 つだけ持ち、腸内SNS のタブを開く前から残す。
/// 記録を足してその日の依頼が変わった時に `prefetch(source:request:requestDay:delay:now:)` で先に受け取っておき、画面を開くたびと引っ張って更新するたびに `load(source:request:requestDay:isPulled:)` で受け取り直す。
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
    /// 最後に始めた `load(source:request:requestDay:isPulled:)` の番号。結果を出す時に、後から始めた受け取りがあるかを確かめるために使う
    private(set) var latestLoadNumber = 0
    /// 最後に始めた `load(source:request:requestDay:isPulled:)` の依頼。まだ始めていない時は nil
    private var latestRequest: GutPostRequest?
    /// 最後に始めた `load(source:request:requestDay:isPulled:)` の依頼を作った日の区間。まだ始めていない時は nil
    private var latestRequestDay: DateInterval?
    /// 最後に始めた `load(source:request:requestDay:isPulled:)` の `source` が、その日の投稿の全部を返すか (`GutPostSource.returnsAllPostsOfDay`)。`source` が無い時は false
    // false: まだ受け取りを始めていない時は、その日の投稿の全部を持つ受け取りが無いため
    private var latestSourceReturnsAllPostsOfDay = false
    /// 受け取りの途中の依頼と、その受け取り。同じ依頼の受け取りが重なった時 (記録の後の先読みの途中に画面を開いた時) に、`source` を 2 回呼ばずにこの受け取りの答えを待つ。
    /// 受け取りは呼んだ側の取り消しで止めない (モデルが作った投稿は `DailyGutPostSource` が端末に置き、次に開いた時に使うため)
    private var inFlightReceiving: (request: GutPostRequest, requestDay: DateInterval, isPulled: Bool, sourceType: ObjectIdentifier, task: Task<[GutPost]?, Never>)?

    /// その日の記録 `request` をもとに `source` から投稿を受け取り直し、受け取った投稿か失敗に置き換える。`requestDay` は `request` を作った日の区間。`isPulled` は利用者が引っ張って更新した時に true で、`source` にそのまま渡す。
    /// 引っ張って更新した時でなく、同じ `request` の引っ張って更新していない受け取りが途中の時は、`source` を呼ばずにその受け取りの答えを使う。引っ張って更新した時は、投稿を足すために `source` を呼ぶ。
    /// 引っ張って更新した受け取りの途中は、同じ `request` でも合流せずに `source` を呼ぶ (引っ張って更新した受け取りが投稿を足し終わるのを待たずに、今の `source` の投稿を出すため)。
    /// `source` の種類 (`DailyGutPostSource` と UI テストの差し替え) が途中の受け取りと違う時も合流しない (違う `source` の投稿を出さないため)。
    /// 開発者メニューで投稿を作るモデルを切り替えても `source` の種類は `DailyGutPostSource` のままのため、切り替える前に始めた受け取りの途中なら、その答えを使う
    /// (開発者メニューのあるビルドだけで起きる。切り替えた先のモデルは、次の受け取りから使う)。
    /// `requestDay` が途中の受け取りと違う時も合流しない (前の日の受け取りの途中に日付が変わり、次の日に同じ内容の依頼で開いた時に、前の日の受け取りの答えを使わないため。issue #131)。
    /// 投稿を出している間の受け取り直しでは `loading` に戻さない (引っ張って更新する時は、iOS の更新の印が読み込み中を表すため)。
    /// 受け取りの途中で次の `load(source:request:requestDay:isPulled:)` が始まった時は、この呼び出しの結果を捨てる (古い結果を出さないため)。
    /// この呼び出しと最後に始めた呼び出しの `source` が両方ともその日の投稿の全部を返し (`GutPostSource.returnsAllPostsOfDay`)、`requestDay` も同じなら、受け取った投稿に今出していない投稿がある時だけは捨てずに出す
    /// (捨てると、足した投稿や、見本の代わりに受け取った投稿が画面に出ないため。今出している投稿だけの時は、後から始めた受け取りが足した投稿の無い、先に読んだ一覧のため。issue #114)。
    /// `source` が nil (アプリの入口で渡していない) の時は失敗にする。
    func load(source: (any GutPostSource)?, request: GutPostRequest, requestDay: DateInterval, isPulled: Bool) async {
        latestLoadNumber += 1
        latestRequest = request
        latestRequestDay = requestDay
        let loadNumber = latestLoadNumber
        // false: source が無い時は失敗を出し、先に始めた受け取りの投稿で失敗の表示を隠さないため
        latestSourceReturnsAllPostsOfDay = source?.returnsAllPostsOfDay ?? false
        guard let source else {
            phase = .failed
            return
        }
        let receiving: Task<[GutPost]?, Never>
        let sourceType = ObjectIdentifier(type(of: source))
        if !isPulled, let inFlightReceiving, !inFlightReceiving.isPulled, inFlightReceiving.sourceType == sourceType, inFlightReceiving.requestDay == requestDay,
            inFlightReceiving.request == request
        {
            receiving = inFlightReceiving.task
        } else {
            receiving = Task { try? await source.posts(request: request, isPulled: isPulled) }
            inFlightReceiving = (request: request, requestDay: requestDay, isPulled: isPulled, sourceType: sourceType, task: receiving)
        }
        let receivedPosts = await receiving.value
        if inFlightReceiving?.task == receiving {
            inFlightReceiving = nil
        }
        guard
            loadNumber == latestLoadNumber
                || (source.returnsAllPostsOfDay && latestSourceReturnsAllPostsOfDay && requestDay == latestRequestDay
                    && receivedPosts.map { hasPostsNotShown(receivedPosts: $0) } == true)
        else { return }
        phase = receivedPosts.map(Phase.loaded) ?? .failed
    }

    /// `latestLoadNumber` が `loadNumber` だった時より後に、`request` の `load(source:request:requestDay:isPulled:)` が始まったかを返す。
    /// 番号も見るのは、それより前に同じ依頼を受け取っていたこと (記録を消して同じものを足し直した時) と見分けるため
    func hasStartedLoading(request: GutPostRequest, after loadNumber: Int) -> Bool {
        latestLoadNumber != loadNumber && latestRequest == request
    }

    /// `delay` 待ってから `load(source:request:requestDay:isPulled:)` (引っ張って更新していない時の受け取り) で `request` の投稿を受け取る。記録が変わった時に、腸内SNS の画面を開く前に呼ぶ。
    /// `requestDay` は `request` を作った日の区間。
    /// 待つ間に取り消された時 (続けて記録が変わり、次の先読みに置き換わった時) は受け取らない。続けて入った記録をまとめて 1 回の受け取りにするため。
    /// 待つ間に同じ依頼の `load(source:request:requestDay:isPulled:)` が始まった時 (腸内SNS を開いた時) も受け取らない。その受け取りが終わった後にもう一度受け取ると、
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
        await load(source: source, request: request, requestDay: requestDay, isPulled: false)
    }

    /// `receivedPosts` に、今出している投稿 (`phase` が `loaded` の時の投稿) に無い ID の投稿があるかを返す。投稿を出していない時 (`loading`・`failed`) は true
    private func hasPostsNotShown(receivedPosts: [GutPost]) -> Bool {
        guard case .loaded(let shownPosts) = phase else { return true }
        return !Set(receivedPosts.map(\.id)).isSubset(of: shownPosts.map(\.id))
    }
}
