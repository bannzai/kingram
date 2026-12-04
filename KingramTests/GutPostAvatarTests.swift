import Testing

@testable import Kingram

/// 腸内SNS の投稿者のアイコンに描く菌の引き当て・色・形のテスト。
/// 菌が無い時の色と形は、見本の「腸内ニュース速報」の投稿 (`documents/design/mock-2026-12-04/index.html` の `#5b6b8c` の球)。
struct GutPostAvatarTests {
    /// 色と形だけを決めた菌を作る
    private func makeBacterium(id: Bacterium.ID, colorHex: String, shape: BacteriumShape) -> Bacterium {
        Bacterium(id: id, name: "菌 \(id)", colorHex: colorHex, shape: shape, metaboliteIDs: [])
    }

    /// 菌を 2 つだけ持つ同梱のデータを作る
    private func makeMaster() -> Master {
        Master(
            foods: [], nutrients: [],
            bacteria: [
                makeBacterium(id: "bacterium:test:a", colorHex: "#112233", shape: .rod),
                makeBacterium(id: "bacterium:test:b", colorHex: "#445566", shape: .branched),
            ],
            metabolites: [], effects: [])
    }

    /// 投稿者の菌の ID が同梱のデータにあれば、その菌を引く。2 つ目の菌も ID で引ける。
    @Test(arguments: ["bacterium:test:a", "bacterium:test:b"])
    func authorBacteriumFound(bacteriumID: Bacterium.ID) {
        #expect(
            gutPostAuthorBacterium(
                author: GutPostAuthor(name: "菌", handle: "h", bacteriumID: bacteriumID), master: makeMaster())?.id
                == bacteriumID)
    }

    /// 菌ではないアカウント・同梱のデータに無い ID・ある ID の後ろに文字が付いた ID・ある ID の先頭の一部だけの ID は、菌を引かない。
    @Test(arguments: [nil, "bacterium:test:c", "bacterium:test:a ", "bacterium:test:"])
    func authorBacteriumNotFound(bacteriumID: Bacterium.ID?) {
        #expect(
            gutPostAuthorBacterium(
                author: GutPostAuthor(name: "菌", handle: "h", bacteriumID: bacteriumID), master: makeMaster()) == nil)
    }

    /// 同梱のデータを渡していない時は、ID があっても菌を引かない。
    @Test func authorBacteriumWithoutMaster() {
        #expect(
            gutPostAuthorBacterium(
                author: GutPostAuthor(name: "菌", handle: "h", bacteriumID: "bacterium:test:a"), master: nil) == nil)
    }

    /// 菌の色が "#RRGGBB" の形なら、その色になる (#000000 と #FFFFFF の両端と、小文字の 16 進を含む)。
    @Test(arguments: [("#112233", 0x112233), ("#000000", 0x000000), ("#FFFFFF", 0xFFFFFF), ("#abcdef", 0xABCDEF)] as [(String, UInt32)])
    func colorFromBacterium(colorHex: String, expected: UInt32) {
        #expect(gutPostAvatarColorHex(bacterium: makeBacterium(id: "x", colorHex: colorHex, shape: .coccus)) == expected)
    }

    /// 菌が無い時と、色が "#RRGGBB" の形で読めない時 (# が無い・桁が足りない・多い・16 進でない・空) は、腸内ニュース速報の色。
    @Test(arguments: [nil, "112233", "#12345", "#1234567", "#GGHHII", "", "x112233", "#+12345"])
    func colorFallback(colorHex: String?) {
        #expect(
            gutPostAvatarColorHex(
                bacterium: colorHex.map { makeBacterium(id: "x", colorHex: $0, shape: .rod) }) == 0x5B6B8C)
    }

    /// 同梱の Master.json の菌は、どれも色が読める (腸内ニュース速報の色に落ちない)。
    @Test func bundledBacteriaColorsAreReadable() throws {
        for bacterium in try loadBundledJSON(type: Master.self, resource: "Master").bacteria {
            #expect(
                gutPostAvatarColorHex(bacterium: bacterium) == UInt32(bacterium.colorHex.dropFirst(), radix: 16),
                "\(bacterium.id)")
        }
    }

    /// 菌の形はその菌の形で、菌が無い時は球。
    @Test(arguments: [BacteriumShape.coccus, .rod, .branched])
    func shapeFromBacterium(shape: BacteriumShape) {
        #expect(gutPostAvatarShape(bacterium: makeBacterium(id: "x", colorHex: "#112233", shape: shape)) == shape)
    }

    /// 菌が無い時の形は球。
    @Test func shapeFallback() {
        #expect(gutPostAvatarShape(bacterium: nil) == .coccus)
    }
}
