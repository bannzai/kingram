import Foundation
import Testing

@testable import Kingram

/// 記録の無い日の依頼。タイムラインの読み込みの段階だけを確かめるテストで使う
private let emptyGutPostRequest = GutPostRequest(meals: [], walkMinutes: 0, stool: nil)

/// 決まった投稿を返す `GutPostSource`。
private struct FixedGutPostSource: GutPostSource {
    /// 返す投稿
    var fixedPosts: [GutPost]

    /// `fixedPosts` をそのまま返す
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        fixedPosts
    }
}

/// 投稿を返せない `GutPostSource`。
private struct FailingGutPostSource: GutPostSource {
    /// 返せなかった理由
    struct Failure: Error {}

    /// いつも `Failure` を投げる
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        throw Failure()
    }
}

/// 呼ぶたびに、決めておいた結果を順に返す `GutPostSource`。
private final class SequencedGutPostSource: GutPostSource {
    /// まだ返していない結果。先頭から返す
    var results: [Result<[GutPost], FailingGutPostSource.Failure>]

    /// 返す結果を順に受け取って作る。呼ぶたびに結果を取り出すため class にしており、class には memberwise init が無いため書いた
    init(results: [Result<[GutPost], FailingGutPostSource.Failure>]) {
        self.results = results
    }

    /// 先頭の結果を取り出して返すか投げる
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        try results.removeFirst().get()
    }
}

/// 呼ぶたびに止まり、テストが `finish(callIndex:result:)` で結果を渡すまで返さない `GutPostSource`。
/// 受け取りの完了の順を、始めた順と逆にするために使う。
private final class GatedGutPostSource: GutPostSource {
    /// その日の投稿の全部を返すものとして扱わせるか
    let returnsAllPostsOfDay: Bool
    /// 呼ばれた順の、止まっている受け取り
    private(set) var waitingCalls: [CheckedContinuation<[GutPost], any Error>] = []

    /// その日の投稿の全部を返すかを決めて作る。止まっている受け取りを覚えるため class にしており、class には memberwise init が無いため書いた
    init(returnsAllPostsOfDay: Bool) {
        self.returnsAllPostsOfDay = returnsAllPostsOfDay
    }

    /// 止まって、テストが渡す結果を返すか投げる
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
        try await withCheckedThrowingContinuation { continuation in
            waitingCalls.append(continuation)
        }
    }

    /// `callIndex` 番目 (0 始まり) に呼ばれた受け取りに `result` を渡して再開させる
    func finish(callIndex: Int, result: Result<[GutPost], FailingGutPostSource.Failure>) {
        waitingCalls[callIndex].resume(with: result.mapError { $0 as any Error })
    }

    /// 止まっている受け取りが `count` 件になるまで待つ
    func waitUntilWaiting(count: Int) async {
        while waitingCalls.count < count {
            await Task.yield()
        }
    }
}

/// 腸内SNS の画面のタイムラインの読み込みの状態のテスト。
@MainActor
struct GutSNSTimelineTests {
    /// 投稿者と本文と時刻を変えた見本の投稿を作る
    private func makePost(handle: String, minutesAgo: Double) -> GutPost {
        GutPost(
            id: UUID(), author: GutPostAuthor(name: "菌 \(handle)", handle: handle, bacteriumID: nil), text: "\(handle) の投稿",
            postedDateTime: Date(timeIntervalSince1970: 1_800_000_000 - minutesAgo * 60))
    }

    /// 段階が受け取った投稿なら、その投稿の ID を並びのまま返す。それ以外の段階は nil
    private func loadedPostIDs(phase: GutSNSTimeline.Phase) -> [GutPost.ID]? {
        if case .loaded(let posts) = phase { posts.map(\.id) } else { nil }
    }

    /// 段階が失敗か
    private func isFailed(phase: GutSNSTimeline.Phase) -> Bool {
        if case .failed = phase { true } else { false }
    }

    /// 画面を開いた直後は読み込み中。
    @Test func startsLoading() {
        if case .loading = GutSNSTimeline().phase {} else { Issue.record("読み込み中で始まっていない") }
    }

    /// 受け取った投稿を、受け取った順のまま並べる。時刻の古い順に渡しても並べ替えない。
    @Test func showsReceivedPostsAsReceived() async {
        let posts = [makePost(handle: "old", minutesAgo: 30), makePost(handle: "new", minutesAgo: 1), makePost(handle: "mid", minutesAgo: 10)]
        let timeline = GutSNSTimeline()
        await timeline.load(source: FixedGutPostSource(fixedPosts: posts), request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == posts.map(\.id))
    }

    /// 1 件だけ受け取った時は、その 1 件を並べる。
    @Test func showsSinglePost() async {
        let post = makePost(handle: "only", minutesAgo: 0)
        let timeline = GutSNSTimeline()
        await timeline.load(source: FixedGutPostSource(fixedPosts: [post]), request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == [post.id])
    }

    /// 投稿が 0 件の時は、失敗ではなく 0 件の投稿として受け取る。
    @Test func emptyPostsAreLoadedNotFailed() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: FixedGutPostSource(fixedPosts: []), request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == [])
    }

    /// 投稿を返せない時は失敗になる。
    @Test func failingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: FailingGutPostSource(), request: emptyGutPostRequest, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
    }

    /// アプリの入口が投稿を受け取るものを渡していない時は失敗になる。
    @Test func missingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: nil, request: emptyGutPostRequest, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
    }

    /// 引っ張って更新すると、並んでいる投稿が、投稿を受け取るものが返した投稿に入れ替わる (前の投稿を残すかは `GutPostSource` の実装が決める)。
    @Test func reloadReplacesPosts() async {
        let first = [makePost(handle: "a", minutesAgo: 1), makePost(handle: "b", minutesAgo: 2)]
        let second = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .success(second)])
        let timeline = GutSNSTimeline()
        await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        await timeline.load(source: source, request: emptyGutPostRequest, isPulled: true)
        #expect(loadedPostIDs(phase: timeline.phase) == second.map(\.id))
    }

    /// 投稿を出した後の更新で失敗すると失敗になり、次の更新で受け取れれば投稿に戻る。
    @Test func failureAfterLoadedAndRecovery() async {
        let first = [makePost(handle: "a", minutesAgo: 1)]
        let third = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .failure(FailingGutPostSource.Failure()), .success(third)])
        let timeline = GutSNSTimeline()
        await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
        await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == third.map(\.id))
    }

    /// `returnsAllPostsOfDay` の `GutPostSource` で、先に始めた受け取りと後に始めた受け取りを始め、後に始めた方を先に、先に始めた方を後に終わらせた時の段階を返す
    private func phaseAfterReversedCompletion(
        returnsAllPostsOfDay: Bool,
        earlierResult: Result<[GutPost], FailingGutPostSource.Failure>,
        laterResult: Result<[GutPost], FailingGutPostSource.Failure>
    ) async -> GutSNSTimeline.Phase {
        let source = GatedGutPostSource(returnsAllPostsOfDay: returnsAllPostsOfDay)
        let timeline = GutSNSTimeline()
        let earlierLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        let laterLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        source.finish(callIndex: 1, result: laterResult)
        await laterLoad.value
        source.finish(callIndex: 0, result: earlierResult)
        await earlierLoad.value
        return timeline.phase
    }

    /// 前の投稿と入れ替える `GutPostSource` では、先に始めた受け取りが後から投稿を返しても、後に始めた受け取りの投稿のまま。
    @Test func earlierSuccessFinishingLastIsDiscarded() async {
        let later = [makePost(handle: "later", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: false, earlierResult: .success([makePost(handle: "earlier", minutesAgo: 1)]), laterResult: .success(later)))
                == later.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` では、先に始めた受け取りが後から終わっても、返した投稿を画面に出す (引っ張って更新と画面を開いた時の読み込みのどちらが先でも、足した投稿を捨てない)。
    @Test func earlierSuccessFinishingLastIsShownWhenSourceReturnsAllPostsOfDay() async {
        let later = makePost(handle: "later", minutesAgo: 2)
        let earlier = [makePost(handle: "earlier", minutesAgo: 1), later]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(returnsAllPostsOfDay: true, earlierResult: .success(earlier), laterResult: .success([later])))
                == earlier.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` でも、先に始めた受け取りが、後に始めた受け取りで足した投稿の無い一覧を後から返した時は、足した投稿を消さない
    /// (画面を開いた時に置き場所の投稿を読んだ受け取りが、引っ張って足した受け取りより後に終わる並び。issue #114)。
    @Test func earlierStalePostsDoNotRemovePostsAddedByLaterLoad() async {
        let old = makePost(handle: "old", minutesAgo: 10)
        let later = [makePost(handle: "added", minutesAgo: 1), old]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(returnsAllPostsOfDay: true, earlierResult: .success([old]), laterResult: .success(later)))
                == later.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、先に始めた受け取りが 0 件を後から返しても、後に始めた受け取りの投稿のまま。
    @Test func earlierEmptyPostsDoNotRemovePostsOfLaterLoad() async {
        let later = [makePost(handle: "later", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(returnsAllPostsOfDay: true, earlierResult: .success([]), laterResult: .success(later)))
                == later.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、後に始めた受け取りが見本を返した後に、先に始めた受け取りが見本と ID の重ならない受け取った投稿を返した時は、その投稿に置き換える
    /// (`ServerGutPostSource` は、その日の投稿が無く受け取れない時に見本を返すため。PR #118 の Codex のレビュー)。
    @Test func earlierReceivedPostsReplaceLaterSamplePosts() async {
        let received = [makePost(handle: "received", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: true, earlierResult: .success(received), laterResult: .success([makePost(handle: "sample", minutesAgo: 1)])))
                == received.map(\.id))
    }

    /// 前の投稿と入れ替える `GutPostSource` (開発者メニューで選んだモデル) の受け取りの途中に、その日の投稿の全部を返す `GutPostSource` の受け取りが始まった時は、後から始めた方の投稿のまま。
    @Test func earlierSuccessOfSourceThatReplacesPostsDoesNotOverwriteLaterSourceThatReturnsAllPostsOfDay() async {
        let earlierSource = GatedGutPostSource(returnsAllPostsOfDay: false)
        let laterSource = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let earlierLoad = Task { await timeline.load(source: earlierSource, request: emptyGutPostRequest, isPulled: true) }
        await earlierSource.waitUntilWaiting(count: 1)
        let laterLoad = Task { await timeline.load(source: laterSource, request: emptyGutPostRequest, isPulled: false) }
        await laterSource.waitUntilWaiting(count: 1)
        let later = [makePost(handle: "later", minutesAgo: 1)]
        laterSource.finish(callIndex: 0, result: .success(later))
        await laterLoad.value
        earlierSource.finish(callIndex: 0, result: .success([makePost(handle: "earlier", minutesAgo: 1)]))
        await earlierLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == later.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、後に始めた受け取りが 0 件を返した後に、先に始めた受け取りが投稿を返した時は、その投稿を出す (消す投稿が無いため)。
    @Test func earlierPostsAreShownAfterLaterEmptyPosts() async {
        let earlier = [makePost(handle: "earlier", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(returnsAllPostsOfDay: true, earlierResult: .success(earlier), laterResult: .success([])))
                == earlier.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、後に始めた受け取りが失敗した後に、先に始めた受け取りが投稿を返した時は、その投稿を出す (消す投稿が無いため)。
    @Test func earlierSuccessReplacesLaterFailureWhenSourceReturnsAllPostsOfDay() async {
        let earlier = [makePost(handle: "earlier", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: true, earlierResult: .success(earlier), laterResult: .failure(FailingGutPostSource.Failure())))
                == earlier.map(\.id))
    }

    /// 受け取った投稿を置いておかない `GutPostSource` (決めた値を持たない実装) は、その日の投稿の全部を返すものとして扱わない。
    @Test func sourcesReturnOnlyTheirOwnPostsByDefault() {
        #expect(!FixedGutPostSource(fixedPosts: []).returnsAllPostsOfDay)
    }

    /// 先に始めた受け取りが後から失敗しても、その日の投稿の全部を返すかにかかわらず、後に始めた受け取りの投稿のまま。
    @Test(arguments: [false, true]) func earlierFailureFinishingLastIsDiscarded(returnsAllPostsOfDay: Bool) async {
        let later = [makePost(handle: "later", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: returnsAllPostsOfDay, earlierResult: .failure(FailingGutPostSource.Failure()), laterResult: .success(later)))
                == later.map(\.id))
    }

    /// 後に始めた受け取りが失敗した後に、先に始めた受け取りが投稿を返しても、失敗のまま。
    @Test func laterFailureIsNotOverwrittenByEarlierSuccess() async {
        #expect(
            isFailed(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: false, earlierResult: .success([makePost(handle: "earlier", minutesAgo: 1)]),
                    laterResult: .failure(FailingGutPostSource.Failure()))))
    }

    /// その日の投稿の全部を返す `GutPostSource` の受け取りの途中に、入れ替える `GutPostSource` (開発者メニューで選んだモデル) の受け取りが始まった時は、後から始めた方の投稿のまま。
    @Test func earlierSuccessDoesNotOverwriteLaterSourceThatReplacesPosts() async {
        let earlierSource = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let earlierLoad = Task { await timeline.load(source: earlierSource, request: emptyGutPostRequest, isPulled: true) }
        await earlierSource.waitUntilWaiting(count: 1)
        let later = [makePost(handle: "later", minutesAgo: 1)]
        await timeline.load(source: FixedGutPostSource(fixedPosts: later), request: emptyGutPostRequest, isPulled: false)
        earlierSource.finish(callIndex: 0, result: .success([makePost(handle: "earlier", minutesAgo: 1)]))
        await earlierLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == later.map(\.id))
    }

    /// 重ならない受け取りでは、最後に終わった受け取りの結果になる (番号の比べ方が、続けて呼んだ時の結果を捨てない)。
    @Test func sequentialLoadsAreNotDiscarded() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: false)
        let timeline = GutSNSTimeline()
        let first = [makePost(handle: "first", minutesAgo: 1)]
        let second = [makePost(handle: "second", minutesAgo: 1)]
        let firstLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        source.finish(callIndex: 0, result: .success(first))
        await firstLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        let secondLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        source.finish(callIndex: 1, result: .success(second))
        await secondLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == second.map(\.id))
    }

    /// 投稿を出している間に受け取り直しを始めても、受け取りが終わるまでは前の投稿のまま (読み込み中に戻さない)。
    @Test func reloadKeepsPostsWhileWaiting() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: false)
        let timeline = GutSNSTimeline()
        let first = [makePost(handle: "first", minutesAgo: 1)]
        let firstLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        source.finish(callIndex: 0, result: .success(first))
        await firstLoad.value
        let secondLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        source.finish(callIndex: 1, result: .success([]))
        await secondLoad.value
    }
}
