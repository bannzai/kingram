import Foundation
import Testing

@testable import Kingram

/// 決まった投稿を返す `GutPostSource`。
private struct FixedGutPostSource: GutPostSource {
    /// 返す投稿
    var fixedPosts: [GutPost]

    /// `fixedPosts` をそのまま返す
    func posts() async throws -> [GutPost] {
        fixedPosts
    }
}

/// 投稿を返せない `GutPostSource`。
private struct FailingGutPostSource: GutPostSource {
    /// 返せなかった理由
    struct Failure: Error {}

    /// いつも `Failure` を投げる
    func posts() async throws -> [GutPost] {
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
    func posts() async throws -> [GutPost] {
        try results.removeFirst().get()
    }
}

/// 腸内SNS の画面のタイムラインの読み込みの状態のテスト。
@MainActor
struct GutSNSTimelineTests {
    /// 投稿者と本文と時刻を変えた見本の投稿を作る
    private func makePost(handle: String, minutesAgo: Double) -> GutPost {
        GutPost(
            id: UUID(), author: GutPostAuthor(name: "菌 \(handle)", handle: handle, bacteriumID: nil), text: "\(handle) の投稿",
            postedDateTime: Date(timeIntervalSince1970: 1_800_000_000 - minutesAgo * 60), likes: 1)
    }

    /// 段階が受け取った投稿なら、その投稿の ID を並びのまま返す。それ以外の段階は nil
    private func loadedPostIDs(_ phase: GutSNSTimeline.Phase) -> [GutPost.ID]? {
        if case .loaded(let posts) = phase { posts.map(\.id) } else { nil }
    }

    /// 段階が失敗か
    private func isFailed(_ phase: GutSNSTimeline.Phase) -> Bool {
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
        await timeline.load(from: FixedGutPostSource(fixedPosts: posts))
        #expect(loadedPostIDs(timeline.phase) == posts.map(\.id))
    }

    /// 1 件だけ受け取った時は、その 1 件を並べる。
    @Test func showsSinglePost() async {
        let post = makePost(handle: "only", minutesAgo: 0)
        let timeline = GutSNSTimeline()
        await timeline.load(from: FixedGutPostSource(fixedPosts: [post]))
        #expect(loadedPostIDs(timeline.phase) == [post.id])
    }

    /// 投稿が 0 件の時は、失敗ではなく 0 件の投稿として受け取る。
    @Test func emptyPostsAreLoadedNotFailed() async {
        let timeline = GutSNSTimeline()
        await timeline.load(from: FixedGutPostSource(fixedPosts: []))
        #expect(loadedPostIDs(timeline.phase) == [])
    }

    /// 投稿を返せない時は失敗になる。
    @Test func failingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(from: FailingGutPostSource())
        #expect(isFailed(timeline.phase))
    }

    /// アプリの入口が投稿を受け取るものを渡していない時は失敗になる。
    @Test func missingSourceShowsFailure() async {
        let timeline = GutSNSTimeline()
        await timeline.load(from: nil)
        #expect(isFailed(timeline.phase))
    }

    /// 引っ張って更新すると、前の投稿が新しく受け取った投稿に入れ替わる。
    @Test func reloadReplacesPosts() async {
        let first = [makePost(handle: "a", minutesAgo: 1), makePost(handle: "b", minutesAgo: 2)]
        let second = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .success(second)])
        let timeline = GutSNSTimeline()
        await timeline.load(from: source)
        #expect(loadedPostIDs(timeline.phase) == first.map(\.id))
        await timeline.load(from: source)
        #expect(loadedPostIDs(timeline.phase) == second.map(\.id))
    }

    /// 投稿を出した後の更新で失敗すると失敗になり、次の更新で受け取れれば投稿に戻る。
    @Test func failureAfterLoadedAndRecovery() async {
        let first = [makePost(handle: "a", minutesAgo: 1)]
        let third = [makePost(handle: "c", minutesAgo: 1)]
        let source = SequencedGutPostSource(results: [.success(first), .failure(FailingGutPostSource.Failure()), .success(third)])
        let timeline = GutSNSTimeline()
        await timeline.load(from: source)
        #expect(loadedPostIDs(timeline.phase) == first.map(\.id))
        await timeline.load(from: source)
        #expect(isFailed(timeline.phase))
        await timeline.load(from: source)
        #expect(loadedPostIDs(timeline.phase) == third.map(\.id))
    }
}
