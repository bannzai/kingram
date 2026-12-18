import Foundation

// Private Cloud Compute の型 (PrivateCloudComputeLanguageModel) は iOS 27 の SDK (Swift 6.4 以降) にしか無いため、コンパイラの版で分ける。
// (bannzai/poppo の Poppo/ChatReading/ReplyGeneration.swift と同じ分け方。Xcode 26.6 で「cannot find type 'LanguageModel' in scope」になった実測がある)
#if compiler(>=6.4)
    import FoundationModels

    /// Private Cloud Compute のモデルに書かせる投稿の組。モデルの出力をこの形に絞るために使う
    @Generable
    nonisolated struct GeneratedGutPosts {
        /// 投稿。5〜8 件は `gutPostInstructions(bacteria:samplePosts:)` の指示 (gut_posts.ts の指示と同じ件数) に合わせる
        @Guide(description: "SNS posts written by gut bacteria about the host's record today", .count(5...8))
        var posts: [GeneratedGutPost]
    }

    /// Private Cloud Compute のモデルに書かせる投稿 1 件 (`functions/src/gut_posts.ts` の schema の posts の 1 件と同じ 4 項目)
    @Generable
    nonisolated struct GeneratedGutPost {
        /// 投稿した菌の名前
        @Guide(description: "The bacterium's name followed by @ or parentheses describing its stance, in Japanese")
        var authorName: String
        /// @ の後ろ
        @Guide(description: "A short handle using only lowercase letters, digits and underscores")
        var authorHandle: String
        /// 同梱の菌の ID
        @Guide(description: "The ID of the bacterium from the given list, copied exactly")
        var authorBacteriumID: String
        /// 本文
        @Guide(description: "The post body in Japanese")
        var text: String
    }

    /// Private Cloud Compute (Apple のサーバーで動く Apple のモデル) に投稿の下書きを書かせる `GutPostWriter`。
    /// 呼ぶには `com.apple.developer.private-cloud-compute` の entitlement を持つ署名が要る (持たない署名では ModelManagerError Code=1046 で失敗する。issue #98 の実測)
    @available(iOS 27.0, macOS 27.0, *)
    nonisolated struct PrivateCloudComputeGutPostWriter: GutPostWriter {
        /// 1 回ごとに新しい会話で `prompt` を渡し、答えの投稿を下書きにして返す
        func drafts(instructions: String, prompt: String) async throws -> [GutPostDraft] {
            try await LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
                .respond(to: prompt, generating: GeneratedGutPosts.self)
                .content.posts
                .map { GutPostDraft(authorName: $0.authorName, authorHandle: $0.authorHandle, authorBacteriumID: $0.authorBacteriumID, text: $0.text) }
        }
    }
#endif

/// このビルド・この端末で使える Private Cloud Compute の `GutPostWriter` を返す。Xcode 27 より前の SDK でビルドした時と、iOS 27 より前の端末と、
/// Private Cloud Compute に対応していない端末 (`deviceNotEligible`) では nil。対応している端末で準備ができていない時 (`systemNotReady`。Apple Intelligence を
/// まだ有効にしていない等) は、後で使えるようになるため writer を返す (作れなかった時は、その日に受け取った投稿か見本を出す)
nonisolated func makePrivateCloudComputeGutPostWriter() -> (any GutPostWriter)? {
    #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *), PrivateCloudComputeLanguageModel().availability != .unavailable(.deviceNotEligible) {
            return PrivateCloudComputeGutPostWriter()
        }
    #endif
    return nil
}
