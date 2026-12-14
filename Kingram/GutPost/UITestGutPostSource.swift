#if DEBUG
    import Foundation

    /// UI テストが、引っ張って更新で投稿を受け取り直したことを確かめるための `GutPostSource`。DEBUG ビルドだけにある。
    /// 呼ぶたびに、何回目の受け取りかを本文に書いた投稿を 1 件返す (見本の投稿は受け取るたびに選び直すため、
    /// 入れ替わったかを UI テストから決まった形で確かめられない)。
    final class UITestGutPostSource: GutPostSource {
        /// これまでに返した回数
        private var returnedCount = 0

        /// 「受け取り N 回目」の本文の投稿を 1 件返す。N は 1 から数える
        func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
            returnedCount += 1
            return [
                GutPost(
                    id: UUID(),
                    author: GutPostAuthor(name: "腸内ニュース速報", handle: "gut_news", bacteriumID: nil),
                    text: "受け取り \(returnedCount) 回目",
                    postedDateTime: Date())
            ]
        }
    }

    /// UI テストが、投稿を受け取れなかった時の画面の表示を確かめるための `GutPostSource`。DEBUG ビルドだけにある。
    struct UITestFailingGutPostSource: GutPostSource {
        /// 受け取れなかった理由
        struct Failure: Error {}

        /// いつも `Failure` を投げる
        func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
            throw Failure()
        }
    }

    /// UI テストが、0 件の投稿を受け取った時の画面の表示を確かめるための `GutPostSource`。DEBUG ビルドだけにある。
    struct UITestEmptyGutPostSource: GutPostSource {
        /// いつも 0 件を返す
        func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
            []
        }
    }

    /// UI テストが、最初の受け取りを待っている間の画面の表示を確かめるための `GutPostSource`。DEBUG ビルドだけにある。
    struct UITestNeverReturningGutPostSource: GutPostSource {
        /// 取り消されるまで返さない
        func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost] {
            // 1 時間: UI テストの 1 回の実行より十分長く、テストの間は返らない長さ
            try await Task.sleep(for: .seconds(3_600))
            return []
        }
    }
#endif
