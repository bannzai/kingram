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

    /// UI テストが、開発者メニューで Private Cloud Compute を選んだ時に端末のモデルの道 (`PrivateCloudComputeGutPostGenerator`) で投稿を受け取ることを、
    /// Private Cloud Compute が答えるかどうかに左右されずに確かめるための `GutPostWriter`。DEBUG ビルドだけにある (issue #126)
    nonisolated struct UITestGutPostWriter: GutPostWriter {
        /// 書き手にする菌の ID。`allowedGutPosts(drafts:bacteria:foods:now:makeID:)` で捨てられないよう、同梱の菌の ID を渡す
        var authorBacteriumID: String

        /// `uiTestGutPostWriterText` の本文の下書きを 1 件返す。その日の 2 回目からの生成 (`prompt` に話題の文がある) では、本文の後ろに話題を足す
        /// (引っ張って足した投稿が、同じ本文として足されずに終わらないようにし、UI テストが足した投稿を見分けるため)
        func drafts(instructions: String, prompt: String) async throws -> [GutPostDraft] {
            [
                GutPostDraft(
                    authorName: "UI テストの菌", authorHandle: "ui_test", authorBacteriumID: authorBacteriumID,
                    // ?? "": その日の最初の生成は話題が無く、本文をそのまま使うため
                    text: uiTestGutPostWriterText + (additionalGutPostTopics.first(where: { prompt.contains("「\($0)」") }).map { " 足した回 \($0)" } ?? ""))
            ]
        }
    }

    /// `UITestGutPostWriter` が書く投稿の本文。サーバーの道と同梱の見本の投稿には無い文にし、端末のモデルの道を通ったことを UI テストから見分ける
    nonisolated let uiTestGutPostWriterText = "端末のモデルの道で書いた UI テストの投稿"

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
