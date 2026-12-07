import Foundation

/// 同梱の見本 (SampleGutPosts.json) から投稿を返す。サーバーの AI の投稿を受け取れない日 (上限・通信の失敗・Firebase の設定の無いビルド) に `ServerGutPostSource` が代わりに出す。
/// 呼ぶたびに、見本から選ぶ投稿と並びが変わる。
struct SampleGutPostSource {
    /// 同梱の見本の全部。postedDateTime は、見本どうしの投稿の時刻の間隔を決めるためだけに使う
    var samplePosts: [GutPost]
    /// 1 回に返す投稿の数 (調整値の「腸内SNS を開いた時に並べる見本の投稿の数」)。0 以下なら投稿を返さない
    var postsPerOpen: Int
    /// 今の時刻。返す投稿の時刻は、これを一番新しい投稿の時刻として付け直す
    var now: () -> Date = { Date() }

    /// 見本から `postsPerOpen` 件を選んで並びを混ぜ、新しい順の時刻を付け直して返す。
    /// 付け直す時刻は、選んだ見本の「選んだ中で一番新しい投稿からの間隔」を短い順に並べて、今の時刻から引いたもの。
    func posts() async throws -> [GutPost] {
        var chosen = Array(samplePosts.shuffled().prefix(max(0, postsPerOpen)))
        guard let newestChosenDateTime = chosen.map(\.postedDateTime).max() else {
            return []
        }
        let agoIntervals = chosen.map { newestChosenDateTime.timeIntervalSince($0.postedDateTime) }.sorted()
        let currentDateTime = now()
        for index in chosen.indices {
            chosen[index].postedDateTime = currentDateTime.addingTimeInterval(-agoIntervals[index])
        }
        return chosen
    }
}
