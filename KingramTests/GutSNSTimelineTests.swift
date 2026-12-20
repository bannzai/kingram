import Foundation
import Testing

@testable import Kingram

/// 記録の無い日の依頼。タイムラインの読み込みの段階だけを確かめるテストで使う
private let emptyGutPostRequest = GutPostRequest(meals: [], walkMinutes: 0, stool: nil)

/// 歩いた分数だけが `minutes` の依頼。記録が変わって依頼が変わったことを表すために使う
private nonisolated func walkGutPostRequest(minutes: Int) -> GutPostRequest {
    GutPostRequest(meals: [], walkMinutes: minutes, stool: nil)
}

/// 食べたものの量が順に `grams` (量を入れていないものは nil)、旅立った菌の数が `departedCount` (うんちが無い時は nil) の依頼。足した記録と直した記録を見分けることを確かめるために使う
private nonisolated func mealsGutPostRequest(grams: [Double?], departedCount: Int? = nil) -> GutPostRequest {
    GutPostRequest(
        meals: grams.map { GutPostRequest.Meal(foodName: "ごぼう", grams: $0) }, walkMinutes: 0, stool: departedCount.map { GutPostRequest.Stool(departedCount: $0) })
}

/// 先読みの依頼を作った日。2026-12-12 の 0 時 (UTC) から 1 日。日付の変わり目の前後を確かめるため、決まった日にする
private let testDay = DateInterval(start: Date(timeIntervalSince1970: 1_797_033_600), duration: 24 * 60 * 60)

/// `testDay` の次の日。受け取りの途中に日付が変わった後の依頼を表すために使う
private let nextTestDay = DateInterval(start: testDay.end, duration: 24 * 60 * 60)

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
    /// `waitingCalls` のうち、もう結果を渡した受け取りの番号 (0 始まり)
    private var finishedCallIndices: Set<Int> = []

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
        finishedCallIndices.insert(callIndex)
    }

    /// まだ結果を渡していない受け取りすべてに失敗を渡して再開させる。待ちが取り消された後に、止まったままの受け取りを残さないために使う
    func failUnfinishedCalls() {
        for callIndex in waitingCalls.indices where !finishedCallIndices.contains(callIndex) {
            finish(callIndex: callIndex, result: .failure(FailingGutPostSource.Failure()))
        }
    }

    /// 止まっている受け取りが `count` 件になるまで待つ。`count` 件になれば true、その前にテストが取り消された時 (制限時間を過ぎた時) は false を返す
    @discardableResult
    func waitUntilWaiting(count: Int) async -> Bool {
        while waitingCalls.count < count && !Task.isCancelled {
            await Task.yield()
        }
        return waitingCalls.count >= count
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
        await timeline.load(source: FixedGutPostSource(fixedPosts: posts), request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == posts.map(\.id))
    }

    /// 1 件だけ受け取った時は、その 1 件を並べる。
    @Test func showsSinglePost() async {
        let post = makePost(handle: "only", minutesAgo: 0)
        let timeline = GutSNSTimeline()
        await timeline.load(source: FixedGutPostSource(fixedPosts: [post]), request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == [post.id])
    }

    /// 投稿が 0 件の時は、失敗ではなく 0 件の投稿として受け取る。
    @Test func emptyPostsAreLoadedNotFailed() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: FixedGutPostSource(fixedPosts: []), request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == [])
    }

    /// 投稿を返せない時は失敗になる。
    @Test func failingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: FailingGutPostSource(), request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
    }

    /// アプリの入口が投稿を受け取るものを渡していない時は失敗になる。
    @Test func missingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(source: nil, request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
    }

    /// 引っ張って更新すると、並んでいる投稿が、投稿を受け取るものが返した投稿に入れ替わる (前の投稿を残すかは `GutPostSource` の実装が決める)。
    @Test func reloadReplacesPosts() async {
        let first = [makePost(handle: "a", minutesAgo: 1), makePost(handle: "b", minutesAgo: 2)]
        let second = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .success(second)])
        let timeline = GutSNSTimeline()
        await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: true)
        #expect(loadedPostIDs(phase: timeline.phase) == second.map(\.id))
    }

    /// 投稿を出した後の更新で失敗すると失敗になり、次の更新で受け取れれば投稿に戻る。
    @Test func failureAfterLoadedAndRecovery() async {
        let first = [makePost(handle: "a", minutesAgo: 1)]
        let third = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .failure(FailingGutPostSource.Failure()), .success(third)])
        let timeline = GutSNSTimeline()
        await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
        #expect(isFailed(phase: timeline.phase))
        await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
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
        let earlierLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        // 同じ依頼の受け取りは重ならず 1 回にまとまるため、後の受け取りは記録が変わった後の別の依頼にする
        let laterLoad = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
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
    /// (`DailyGutPostSource` は、その日の投稿が無く受け取れない時に見本を返すため。PR #118 の Codex のレビュー)。
    @Test func earlierReceivedPostsReplaceLaterSamplePosts() async {
        let received = [makePost(handle: "received", minutesAgo: 1)]
        #expect(
            loadedPostIDs(
                phase: await phaseAfterReversedCompletion(
                    returnsAllPostsOfDay: true, earlierResult: .success(received), laterResult: .success([makePost(handle: "sample", minutesAgo: 1)])))
                == received.map(\.id))
    }

    /// 前の投稿と入れ替える `GutPostSource` (同梱の見本など) の受け取りの途中に、その日の投稿の全部を返す `GutPostSource` の受け取りが始まった時は、後から始めた方の投稿のまま。
    @Test func earlierSuccessOfSourceThatReplacesPostsDoesNotOverwriteLaterSourceThatReturnsAllPostsOfDay() async {
        let earlierSource = GatedGutPostSource(returnsAllPostsOfDay: false)
        let laterSource = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let earlierLoad = Task { await timeline.load(source: earlierSource, request: emptyGutPostRequest, requestDay: testDay, isPulled: true) }
        await earlierSource.waitUntilWaiting(count: 1)
        let laterLoad = Task { await timeline.load(source: laterSource, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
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

    /// その日の投稿の全部を返す `GutPostSource` の受け取りの途中に、入れ替える `GutPostSource` (UI テストの差し替え) の受け取りが始まった時は、後から始めた方の投稿のまま。
    @Test func earlierSuccessDoesNotOverwriteLaterSourceThatReplacesPosts() async {
        let earlierSource = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let earlierLoad = Task { await timeline.load(source: earlierSource, request: emptyGutPostRequest, requestDay: testDay, isPulled: true) }
        await earlierSource.waitUntilWaiting(count: 1)
        let later = [makePost(handle: "later", minutesAgo: 1)]
        await timeline.load(source: FixedGutPostSource(fixedPosts: later), request: emptyGutPostRequest, requestDay: testDay, isPulled: false)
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
        let firstLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        source.finish(callIndex: 0, result: .success(first))
        await firstLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        let secondLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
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
        let firstLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        source.finish(callIndex: 0, result: .success(first))
        await firstLoad.value
        let secondLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        #expect(loadedPostIDs(phase: timeline.phase) == first.map(\.id))
        source.finish(callIndex: 1, result: .success([]))
        await secondLoad.value
    }

    // MARK: - 記録の後の先読み (issue #90)

    /// 同じ日のうちに依頼が変わった時は、その日の区間と変わった後の依頼を先読みする。
    @Test func sameDayChangeReturnsNewRequest() {
        #expect(
            addedRecordGutPostRequest(compared: [testDay: emptyGutPostRequest], new: [testDay: walkGutPostRequest(minutes: 10)])
                == [testDay: walkGutPostRequest(minutes: 10)])
    }

    /// 前の日に先読みしたのと同じ内容の依頼を今日作った時も、前の日の先読みと違う値を返す (`.task(id:)` が受け取りを始め直す)。
    @Test func sameRequestOnNextDayDiffersFromPreviousDay() {
        let nextDay = DateInterval(start: testDay.end, duration: testDay.duration)
        let nextDayChange = addedRecordGutPostRequest(compared: [nextDay: emptyGutPostRequest], new: [nextDay: walkGutPostRequest(minutes: 10)])
        #expect(nextDayChange != nil)
        #expect(nextDayChange != addedRecordGutPostRequest(compared: [testDay: emptyGutPostRequest], new: [testDay: walkGutPostRequest(minutes: 10)]))
    }

    /// 日付が変わった後の最初の評価で依頼が変わって見えた時 (前の日の記録を直しただけの時を含む) は、先読みしない。
    @Test func dayChangeReturnsNil() {
        let nextDay = DateInterval(start: testDay.end, duration: testDay.duration)
        #expect(addedRecordGutPostRequest(compared: [testDay: walkGutPostRequest(minutes: 10)], new: [nextDay: emptyGutPostRequest]) == nil)
        #expect(addedRecordGutPostRequest(compared: [testDay: emptyGutPostRequest], new: [nextDay: walkGutPostRequest(minutes: 10)]) == nil)
    }

    /// 記録を足した時だけ先読みし、量の直しと記録の削除では先読みしない。
    @Test(
        arguments: [
            // 食べたものを足した
            (mealsGutPostRequest(grams: []), mealsGutPostRequest(grams: [nil]), true),
            // 量を入れた・直した・空に戻した
            (mealsGutPostRequest(grams: [nil]), mealsGutPostRequest(grams: [100]), false),
            (mealsGutPostRequest(grams: [100]), mealsGutPostRequest(grams: [50]), false),
            (mealsGutPostRequest(grams: [100]), mealsGutPostRequest(grams: [nil]), false),
            // 食べたものを消した
            (mealsGutPostRequest(grams: [nil, nil]), mealsGutPostRequest(grams: [nil]), false),
            // 歩いた記録を足した・消した
            (walkGutPostRequest(minutes: 10), walkGutPostRequest(minutes: 20), true),
            (walkGutPostRequest(minutes: 20), walkGutPostRequest(minutes: 10), false),
            // 最初のうんち (旅立った菌が 0 匹の時を含む)・2 回目のうんちを足した、うんちを消した
            (mealsGutPostRequest(grams: [nil]), mealsGutPostRequest(grams: [nil], departedCount: 0), true),
            (mealsGutPostRequest(grams: [nil], departedCount: 1), mealsGutPostRequest(grams: [nil], departedCount: 2), true),
            (mealsGutPostRequest(grams: [nil], departedCount: 2), mealsGutPostRequest(grams: [nil], departedCount: 1), false),
            (mealsGutPostRequest(grams: [nil], departedCount: 1), mealsGutPostRequest(grams: [nil]), false),
            // うんちの後に量を入れて、旅立った菌の数が増えた
            (mealsGutPostRequest(grams: [nil], departedCount: 1), mealsGutPostRequest(grams: [100], departedCount: 5), false),
        ] as [(GutPostRequest, GutPostRequest, Bool)])
    func onlyAddedRecordsArePrefetched(compared: GutPostRequest, new: GutPostRequest, expectsPrefetch: Bool) {
        #expect(addedRecordGutPostRequest(compared: [testDay: compared], new: [testDay: new]) == (expectsPrefetch ? [testDay: new] : nil))
    }

    /// 先読みの待ちの間の変化は、待ち始める前の依頼と比べる。足してすぐ量を入れた時は量の入った依頼を先読みし、足してすぐ消した時は先読みしない。
    @Test func changesWhileWaitingAreComparedWithRequestBeforeWaiting() {
        let compared = comparedGutPostRequest(
            old: [testDay: mealsGutPostRequest(grams: [nil])], waitingCompared: [testDay: emptyGutPostRequest], hasStartedLoading: false)
        #expect(compared == [testDay: emptyGutPostRequest])
        #expect(addedRecordGutPostRequest(compared: compared, new: [testDay: mealsGutPostRequest(grams: [100])]) == [testDay: mealsGutPostRequest(grams: [100])])
        #expect(addedRecordGutPostRequest(compared: compared, new: [testDay: emptyGutPostRequest]) == nil)
    }

    /// 先読みを始めていない時と、先読みの依頼をもう受け取り始めた時の変化は、直前の依頼と比べる。
    @Test func changesAfterReceivingStartedAreComparedWithPreviousRequest() {
        let old = [testDay: mealsGutPostRequest(grams: [nil])]
        #expect(comparedGutPostRequest(old: old, waitingCompared: nil, hasStartedLoading: false) == old)
        #expect(comparedGutPostRequest(old: old, waitingCompared: [testDay: emptyGutPostRequest], hasStartedLoading: true) == old)
    }

    /// 受け取りが始まったかは、番号を控えた後に始まった、同じ依頼の受け取りだけで見る。前に同じ依頼を受け取っていても (記録を消して同じものを足し直した時)、始まったとみなさない。
    @Test func hasStartedLoadingIgnoresEarlierLoadOfSameRequest() async {
        let timeline = GutSNSTimeline()
        let source = FixedGutPostSource(fixedPosts: [])
        await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false)
        let loadNumber = timeline.latestLoadNumber
        #expect(!timeline.hasStartedLoading(request: walkGutPostRequest(minutes: 10), after: loadNumber))
        await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false)
        #expect(timeline.hasStartedLoading(request: walkGutPostRequest(minutes: 10), after: loadNumber))
        #expect(!timeline.hasStartedLoading(request: walkGutPostRequest(minutes: 20), after: loadNumber))
    }

    /// 先読みの待ちの間に同じ依頼で画面を開いた受け取りが終わっていたら、先読みは `source` を呼ばない。違う依頼の受け取りだった時は呼ぶ。
    @Test(arguments: [(10, 1), (20, 2)])
    func prefetchSkipsWhenSameRequestWasLoadedWhileWaiting(openedWalkMinutes: Int, expectedCallCount: Int) async {
        // 呼ばれた回数は、返していない結果の残りから数える
        let source = SequencedGutPostSource(results: [.success([]), .success([])])
        let timeline = GutSNSTimeline()
        // 0.5 秒: 下の受け取りが、待ちの間に始まって終わる長さ
        let prefetch = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .milliseconds(500), now: { testDay.start }) }
        // 20 回: loadJoinsInFlightPrefetchOfSameRequest と同じ。先読みが待ちに入るまで進める
        for _ in 0..<20 {
            await Task.yield()
        }
        await timeline.load(source: source, request: walkGutPostRequest(minutes: openedWalkMinutes), requestDay: testDay, isPulled: false)
        await prefetch.value
        #expect(source.results.count == 2 - expectedCallCount)
    }

    /// 先読みの受け取りの途中に、同じ依頼で画面を開いた時の受け取りが始まっても、`source` は 1 回だけ呼ばれ、どちらも同じ投稿を受け取る。
    @Test func loadJoinsInFlightPrefetchOfSameRequest() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: false)
        let timeline = GutSNSTimeline()
        let posts = [makePost(handle: "prefetched", minutesAgo: 1)]
        let prefetch = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .zero, now: { testDay.start }) }
        await source.waitUntilWaiting(count: 1)
        let open = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
        // 画面を開いた時の受け取りが、待ちに入るまで進める。20 回: load の中で待ちに入るまでの中断は task の開始と `receiving.value` の 2 つで、
        // 並んで動くほかの task に順番を譲っても足りる回数として、2 の 10 倍にした
        for _ in 0..<20 {
            await Task.yield()
        }
        #expect(source.waitingCalls.count == 1)
        source.finish(callIndex: 0, result: .success(posts))
        await prefetch.value
        await open.value
        #expect(loadedPostIDs(phase: timeline.phase) == posts.map(\.id))
    }

    /// 引っ張って更新した受け取りの途中に、同じ依頼で画面を開いた時は、合流せずに `source` をもう 1 回呼ぶ
    // timeLimit: 合流の条件を壊すと 2 回目の呼び出しを待ち続けるため、1 分で取り消して失敗にする (取り消されると待ちをやめ、止まっている受け取りを失敗で終わらせる)
    @Test(.timeLimit(.minutes(1))) func openingDoesNotJoinInFlightPullOfSameRequest() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let pull = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: true) }
        await source.waitUntilWaiting(count: 1)
        let opening = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
        guard await source.waitUntilWaiting(count: 2) else {
            source.failUnfinishedCalls()
            Issue.record("引っ張って更新した受け取りに合流し、source を 2 回目に呼ばなかった")
            return
        }
        let posts = [makePost(handle: "pulled", minutesAgo: 0)]
        source.finish(callIndex: 0, result: .success(posts))
        source.finish(callIndex: 1, result: .success(posts))
        await pull.value
        await opening.value
        #expect(source.waitingCalls.count == 2)
    }

    /// 引っ張っていない受け取りの途中に、別の種類の `source` で同じ依頼の受け取りを始めた時は、合流せずに後の `source` の投稿を出す (違う `source` の投稿を出さないため)
    // timeLimit: 合流の条件を壊すと後の受け取りが先の受け取りを待ち続けるため、1 分で取り消して失敗にする (取り消されると待ちをやめ、止まっている受け取りを失敗で終わらせる)
    @Test(.timeLimit(.minutes(1))) func loadDoesNotJoinInFlightReceivingOfOtherSourceType() async {
        let gated = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let laterPosts = [makePost(handle: "later", minutesAgo: 0)]
        let earlier = Task { await timeline.load(source: gated, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
        await gated.waitUntilWaiting(count: 1)
        let later = Task { await timeline.load(source: FixedGutPostSource(fixedPosts: laterPosts), request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
        while loadedPostIDs(phase: timeline.phase) != laterPosts.map(\.id) && !Task.isCancelled {
            await Task.yield()
        }
        guard !Task.isCancelled else {
            gated.failUnfinishedCalls()
            Issue.record("別の種類の source の受け取りに合流し、後の source の投稿が出なかった")
            return
        }
        gated.finish(callIndex: 0, result: .success([makePost(handle: "earlier", minutesAgo: 1)]))
        await earlier.value
        await later.value
        #expect(loadedPostIDs(phase: timeline.phase) == laterPosts.map(\.id))
    }

    /// 前の日の先読みの受け取りの途中に日付が変わり、次の日に同じ内容の依頼で画面を開いた時は、合流せずに `source` をもう 1 回呼び、次の日の受け取りの投稿を出す (issue #131)
    // timeLimit: 合流の条件を壊すと 2 回目の呼び出しを待ち続けるため、1 分で取り消して失敗にする (取り消されると待ちをやめ、止まっている受け取りを失敗で終わらせる)
    @Test(.timeLimit(.minutes(1))) func loadOnNextDayDoesNotJoinInFlightPrefetchOfPreviousDay() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: false)
        let timeline = GutSNSTimeline()
        let prefetch = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .zero, now: { testDay.start }) }
        await source.waitUntilWaiting(count: 1)
        let open = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: nextTestDay, isPulled: false) }
        guard await source.waitUntilWaiting(count: 2) else {
            source.failUnfinishedCalls()
            Issue.record("前の日の先読みの受け取りに合流し、source を 2 回目に呼ばなかった")
            return
        }
        let nextDayPosts = [makePost(handle: "nextDay", minutesAgo: 0)]
        source.finish(callIndex: 1, result: .success(nextDayPosts))
        source.finish(callIndex: 0, result: .success([makePost(handle: "previousDay", minutesAgo: 1)]))
        await prefetch.value
        await open.value
        #expect(loadedPostIDs(phase: timeline.phase) == nextDayPosts.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、前の日に始めた受け取りが、次の日に始めた受け取りより後に今出していない投稿を返しても、出さずに次の日の投稿のまま (issue #131)
    @Test func previousDayPostsFinishingLastAreNotShown() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let previousDayLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        // 合流の条件と分けて確かめるため、次の日の依頼は記録が変わった後の別の依頼にする
        let nextDayLoad = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: nextTestDay, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        let nextDayPosts = [makePost(handle: "nextDay", minutesAgo: 0)]
        source.finish(callIndex: 1, result: .success(nextDayPosts))
        await nextDayLoad.value
        source.finish(callIndex: 0, result: .success([makePost(handle: "previousDay", minutesAgo: 1)]))
        await previousDayLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == nextDayPosts.map(\.id))
    }

    /// その日の投稿の全部を返す `GutPostSource` で、前の日に始めた受け取りが、次の日に始めた受け取りより先に終わっても、前の日の投稿を出さずに読み込み中のまま待つ (issue #131)
    @Test func previousDayPostsFinishingFirstAreNotShown() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let previousDayLoad = Task { await timeline.load(source: source, request: emptyGutPostRequest, requestDay: testDay, isPulled: false) }
        await source.waitUntilWaiting(count: 1)
        // 合流の条件と分けて確かめるため、次の日の依頼は記録が変わった後の別の依頼にする
        let nextDayLoad = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: nextTestDay, isPulled: false) }
        await source.waitUntilWaiting(count: 2)
        source.finish(callIndex: 0, result: .success([makePost(handle: "previousDay", minutesAgo: 1)]))
        await previousDayLoad.value
        if case .loading = timeline.phase {} else { Issue.record("前の日の受け取りの結果を出した") }
        let nextDayPosts = [makePost(handle: "nextDay", minutesAgo: 0)]
        source.finish(callIndex: 1, result: .success(nextDayPosts))
        await nextDayLoad.value
        #expect(loadedPostIDs(phase: timeline.phase) == nextDayPosts.map(\.id))
    }

    /// 先読みの受け取りの途中に、同じ依頼で引っ張って更新した時は、合流せずに `source` をもう 1 回呼ぶ (引っ張って更新すると投稿を足すため)
    // timeLimit: 合流の条件を壊すと 2 回目の呼び出しを待ち続けるため、1 分で取り消して失敗にする (取り消されると待ちをやめ、止まっている受け取りを失敗で終わらせる)
    @Test(.timeLimit(.minutes(1))) func pullDoesNotJoinInFlightPrefetchOfSameRequest() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: true)
        let timeline = GutSNSTimeline()
        let pulledPosts = [makePost(handle: "pulled", minutesAgo: 0), makePost(handle: "prefetched", minutesAgo: 1)]
        let prefetch = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .zero, now: { testDay.start }) }
        await source.waitUntilWaiting(count: 1)
        let pull = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: true) }
        guard await source.waitUntilWaiting(count: 2) else {
            source.failUnfinishedCalls()
            Issue.record("引っ張って更新した受け取りが先読みに合流し、source を 2 回目に呼ばなかった")
            return
        }
        source.finish(callIndex: 0, result: .success([makePost(handle: "prefetched", minutesAgo: 1)]))
        await prefetch.value
        source.finish(callIndex: 1, result: .success(pulledPosts))
        await pull.value
        #expect(source.waitingCalls.count == 2)
        #expect(loadedPostIDs(phase: timeline.phase) == pulledPosts.map(\.id))
    }

    /// 先読みの受け取りの途中に同じ依頼で画面を開き、その受け取りが失敗した時は、`source` を 1 回だけ呼び、どちらも失敗の段階にする
    /// (合流した側が受け取り直さずに失敗を出す。引っ張って更新すれば受け取り直せる)
    @Test func loadJoinedToFailingPrefetchShowsFailure() async {
        let source = GatedGutPostSource(returnsAllPostsOfDay: false)
        let timeline = GutSNSTimeline()
        let prefetch = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .zero, now: { testDay.start }) }
        await source.waitUntilWaiting(count: 1)
        let open = Task { await timeline.load(source: source, request: walkGutPostRequest(minutes: 10), requestDay: testDay, isPulled: false) }
        // 20 回: loadJoinsInFlightPrefetchOfSameRequest と同じ
        for _ in 0..<20 {
            await Task.yield()
        }
        #expect(source.waitingCalls.count == 1)
        source.finish(callIndex: 0, result: .failure(FailingGutPostSource.Failure()))
        await prefetch.value
        await open.value
        #expect(isFailed(phase: timeline.phase))
    }

    /// 待つ間に取り消された先読み (続けて記録が変わった時) は、`source` を呼ばず、段階も変えない。
    @Test func prefetchCancelledWhileWaitingDoesNotCallSource() async {
        let generator = CountingGutPostGenerator(answer: [])
        let timeline = GutSNSTimeline()
        // 60 秒: 取り消すまでに待ちが終わらない長さ
        let prefetch = Task { await timeline.prefetch(source: generatorSource(generator: generator), request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .seconds(60), now: { testDay.start }) }
        prefetch.cancel()
        await prefetch.value
        #expect(generator.receivedRequests.isEmpty)
        if case .loading = timeline.phase {} else { Issue.record("取り消した先読みで段階が変わった") }
    }

    /// 続けて記録が 3 回変わり、前の先読みを取り消しながら始めた時 (`.task(id:)` が前の task を取り消す時) は、最後の依頼で 1 回だけ呼ぶ。
    @Test func burstOfChangesCallsSourceOnceWithLastRequest() async {
        let generator = CountingGutPostGenerator(answer: [])
        let source = generatorSource(generator: generator)
        let timeline = GutSNSTimeline()
        var previous: Task<Void, Never>?
        for minutes in [10, 20, 30] {
            previous?.cancel()
            // 0.2 秒: 次の変化を始めるまでに待ちが終わらない長さ
            previous = Task { await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: minutes), requestDay: testDay, delay: .milliseconds(200), now: { testDay.start }) }
        }
        await previous?.value
        #expect(generator.receivedRequests == [walkGutPostRequest(minutes: 30)])
    }

    /// 記録が 3 回変わり、そのたびに先読みが終わってから腸内SNS の画面を開いて引っ張って更新しても、投稿を作る呼び出しは記録の 3 回だけで、
    /// 画面を開いた時と更新した時はその日に受け取った投稿を使って呼ばない。画面を開いた時には先読みの投稿が出ている。
    @Test func generationsDoNotExceedChangedRecords() async {
        let posts = [makePost(handle: "server", minutesAgo: 1)]
        let generator = CountingGutPostGenerator(answer: posts)
        let source = generatorSource(generator: generator)
        let timeline = GutSNSTimeline()
        for minutes in [10, 20, 30] {
            await timeline.prefetch(source: source, request: walkGutPostRequest(minutes: minutes), requestDay: testDay, delay: .zero, now: { testDay.start })
        }
        #expect(loadedPostIDs(phase: timeline.phase) == posts.map(\.id))
        await timeline.load(source: source, request: walkGutPostRequest(minutes: 30), requestDay: testDay, isPulled: false)
        await timeline.load(source: source, request: walkGutPostRequest(minutes: 30), requestDay: testDay, isPulled: false)
        #expect(generator.receivedRequests == [10, 20, 30].map { walkGutPostRequest(minutes: $0) })
    }

    /// 先読みの後に量を入れてから腸内SNS の画面を開いて引っ張って更新すると、投稿を作る呼び出しは先読みの 1 回と、開いた時の量の入った依頼の 1 回だけになる。
    @Test func openingAfterEditingGramsGeneratesOnce() async {
        let generator = CountingGutPostGenerator(answer: [makePost(handle: "server", minutesAgo: 1)])
        let source = generatorSource(generator: generator)
        let timeline = GutSNSTimeline()
        await timeline.prefetch(source: source, request: mealsGutPostRequest(grams: [nil]), requestDay: testDay, delay: .zero, now: { testDay.start })
        await timeline.load(source: source, request: mealsGutPostRequest(grams: [100]), requestDay: testDay, isPulled: false)
        await timeline.load(source: source, request: mealsGutPostRequest(grams: [100]), requestDay: testDay, isPulled: false)
        #expect(generator.receivedRequests == [mealsGutPostRequest(grams: [nil]), mealsGutPostRequest(grams: [100])])
    }

    /// 待った後の今が依頼を作った日の外 (日付が変わった後) の時は、前の日の記録を次の日の投稿にしないため `source` を呼ばず、段階も変えない。
    /// 日の終わりちょうどと日の始まりの 1 秒前は日の外として呼ばず、日の終わりの 1 秒前と日の始まりちょうどは同じ日として呼ぶ。
    // 日の始まりは testDay の長さ (24 時間 = 86,400 秒) を書く。testDay は既定の actor (MainActor) の値で、@Test の引数からは読めないため。
    // 式で書くと引数の配列の型の推論が CI のコンパイラの制限時間を超えたため、値をそのまま書く
    @Test(arguments: [(-1.0, true), (0.0, false), (1.0, false), (-86_400.0, true), (-86_401.0, false)] as [(TimeInterval, Bool)])
    func prefetchSkipsWhenDayChangedWhileWaiting(secondsFromDayEnd: TimeInterval, expectsCall: Bool) async {
        let generator = CountingGutPostGenerator(answer: [])
        let timeline = GutSNSTimeline()
        await timeline.prefetch(
            source: generatorSource(generator: generator), request: walkGutPostRequest(minutes: 10), requestDay: testDay, delay: .zero,
            now: { testDay.end.addingTimeInterval(secondsFromDayEnd) })
        #expect(generator.receivedRequests == (expectsCall ? [walkGutPostRequest(minutes: 10)] : []))
        if !expectsCall {
            if case .loading = timeline.phase {} else { Issue.record("日付が変わった後の先読みで段階が変わった") }
        }
    }

    /// `generator` に作ってもらい、テストごとに別のファイルに投稿を置く `DailyGutPostSource`。公開の投稿は送らない (サーバーを渡さない)
    private func generatorSource(generator: CountingGutPostGenerator) -> DailyGutPostSource {
        DailyGutPostSource(
            generator: generator, server: nil, sampleSource: SampleGutPostSource(samplePosts: [], postsPerOpen: 0),
            cache: GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "GutSNSTimelineTests-\(UUID().uuidString).json")),
            isSendingAllowed: { _ in true })
    }
}
