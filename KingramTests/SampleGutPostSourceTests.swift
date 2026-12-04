import Foundation
import Testing

@testable import Kingram

/// 腸内SNS の見本の投稿を返す実装のテスト。
struct SampleGutPostSourceTests {
    /// 同梱の SampleGutPosts.json を読んだもの
    let samplePosts: [GutPost]

    init() throws {
        samplePosts = try loadBundledJSON([GutPost].self, resource: "SampleGutPosts")
    }

    /// 同梱の見本は 20 件以上あり、立場の違う投稿者が 5 つ以上いる。
    @Test func bundledSampleHasEnoughPostsAndAuthors() {
        #expect(samplePosts.count >= 20)
        #expect(Set(samplePosts.map(\.author.handle)).count >= 5)
        #expect(Set(samplePosts.map(\.id)).count == samplePosts.count)
    }

    /// 投稿者の菌は、同梱のデータに実在する菌を指す。
    @Test func authorsPointToExistingBacteria() throws {
        let bacteriumIDs = Set(try loadBundledJSON(Master.self, resource: "Master").bacteria.map(\.id))
        for post in samplePosts {
            if let id = post.author.bacteriumID {
                #expect(bacteriumIDs.contains(id), "\(post.author.handle) の菌 \(id) が無い")
            }
        }
    }

    /// 返す投稿は、20 件以上ある見本の中から選んだ、調整値の件数の投稿。
    @Test func returnsTheConfiguredNumberOfPostsFromTheSample() async throws {
        let posts = try await SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 12).posts()
        #expect(posts.count == 12)
        #expect(Set(posts.map(\.id)).isSubset(of: Set(samplePosts.map(\.id))))
        #expect(Set(posts.map(\.id)).count == posts.count)
    }

    /// 呼ぶたびに、選ぶ投稿か並びが変わる。
    /// 24 件から 12 件を選んで並べる組み合わせは 10 の 15 乗を超えるため、10 回のうち 1 回も変わらないことは偶然には起きない。
    @Test func eachCallChangesTheChosenPostsOrOrder() async throws {
        let source = SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 12)
        let first = try await source.posts().map(\.id)
        var changed = false
        for _ in 0..<10 {
            if try await source.posts().map(\.id) != first {
                changed = true
            }
        }
        #expect(changed)
    }

    /// 返す投稿は新しい順で、一番新しい投稿の時刻は今の時刻になる。
    @Test func postsAreNewestFirstEndingAtNow() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let times = try await SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 12, now: { now }).posts().map(\.postedDateTime)
        #expect(times.first == now)
        #expect(times == times.sorted(by: >))
        #expect(times.allSatisfy { $0 <= now })
    }

    /// 見本の数より多い件数を頼まれた時は、見本の全部を返す。
    @Test func returnsAllWhenAskedForMoreThanTheSample() async throws {
        #expect(try await SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: samplePosts.count + 5).posts().count == samplePosts.count)
    }

    /// 見本が空なら空を返す。
    @Test func returnsEmptyForEmptySample() async throws {
        #expect(try await SampleGutPostSource(samplePosts: [], postsPerOpen: 12).posts().isEmpty)
    }
}
