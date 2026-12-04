#if DEBUG
    import Foundation

    /// UI テストが、引っ張って更新で投稿を受け取り直したことを確かめるための `GutPostSource`。DEBUG ビルドだけにある。
    /// 呼ぶたびに、何回目の受け取りかを本文に書いた投稿を 1 件返す (見本の投稿は受け取るたびに選び直すため、
    /// 入れ替わったかを UI テストから決まった形で確かめられない)。
    final class UITestGutPostSource: GutPostSource {
        /// これまでに返した回数
        private var returnedCount = 0

        /// 「受け取り N 回目」の本文の投稿を 1 件返す。N は 1 から数える
        func posts() async throws -> [GutPost] {
            returnedCount += 1
            return [
                GutPost(
                    id: UUID(),
                    author: GutPostAuthor(name: "腸内ニュース速報", handle: "gut_news", bacteriumID: nil),
                    text: "受け取り \(returnedCount) 回目",
                    postedDateTime: Date(),
                    likes: returnedCount)
            ]
        }
    }
#endif
