@testable import Kingram

/// テストで使う、同梱の菌 (ビフィズス菌) が書いた投稿の下書き。`text` の既定値は、改行を含む本文が残ることを確かめるため
nonisolated func bifidobacteriumGutPostDraft(text: String = "ごぼう来た\nうれしい") -> GutPostDraft {
    GutPostDraft(authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido_01", authorBacteriumID: "bacterium:genus:bifidobacterium", text: text)
}
