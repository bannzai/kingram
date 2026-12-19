import Foundation
import Testing

@testable import Kingram

/// 決まった数を順に返す乱数 (降り方の散らし方をテストで決めるため)。
struct FixedRandomNumberGenerator: RandomNumberGenerator {
    /// 次に返す数
    var nextValue: UInt64

    /// 今の数を返し、次の数へ進める
    mutating func next() -> UInt64 {
        defer { nextValue = nextValue &* 6_364_136_223_846_793_005 &+ 1 }
        return nextValue
    }
}

/// うんちの絵文字の雨 (issue #154) の、降らせる絵文字と降り方のテスト。
@MainActor
struct StoolRainTests {
    /// 形ごとに、💩 と owner が決めた絵文字の 2 つを交互に降らせる。
    @Test(arguments: [
        (StoolForm.pellets, "🪨"), (.hard, "💎"), (.banana, "🍌"), (.soft, "🫧"), (.watery, "💦"),
    ])
    func eachFormRainsPoopAndFormEmoji(form: StoolForm, formEmoji: String) {
        #expect(stoolRainEmojis(form: form, count: 6, isReduceMotionEnabled: false) == ["💩", formEmoji, "💩", formEmoji, "💩", formEmoji])
    }

    /// 形の無い知らせ (形を知らせていない人・前の版のアプリ) は 💩 だけを降らせる。
    @Test func noticeWithoutFormRainsOnlyPoop() {
        #expect(stoolRainEmojis(form: nil, count: 4, isReduceMotionEnabled: false) == ["💩", "💩", "💩", "💩"])
    }

    /// 視差効果を減らす設定の時は、形があっても無くても降らせない。設定が切の時は降らせる。
    @Test func reduceMotionStopsTheRain() {
        #expect(stoolRainEmojis(form: .banana, count: 100, isReduceMotionEnabled: true).isEmpty)
        #expect(stoolRainEmojis(form: nil, count: 100, isReduceMotionEnabled: true).isEmpty)
        #expect(stoolRainEmojis(form: .banana, count: 100, isReduceMotionEnabled: false).count == 100)
    }

    /// 数が 0 以下の時は降らせない (開発者メニューで 0 にした時)。
    @Test func zeroOrNegativeCountRainsNothing() {
        #expect(stoolRainEmojis(form: .banana, count: 0, isReduceMotionEnabled: false).isEmpty)
        #expect(stoolRainEmojis(form: .banana, count: -1, isReduceMotionEnabled: false).isEmpty)
    }

    /// 降らせる絵文字の数の既定値は 100 個で、同梱の調整値のまま雨を作ると 100 個降る。
    @Test func defaultRainCountIsOneHundred() throws {
        let tuning = try loadTuning(defaults: try #require(UserDefaults(suiteName: "StoolRainTests-\(UUID().uuidString)")))
        #expect(tuning.stoolRainEmojiCount == 100)
        #expect(stoolRainEmojis(form: .watery, count: tuning.stoolRainEmojiCount, isReduceMotionEnabled: false).count == 100)
    }

    /// どの絵文字も、雨の秒数の内に降り始めて落ち切り、画面の横の幅の内に置かれる。
    @Test func dropsFinishWithinRainSeconds() {
        var generator = FixedRandomNumberGenerator(nextValue: 42)
        let drops = stoolRainDrops(emojis: stoolRainEmojis(form: .soft, count: 100, isReduceMotionEnabled: false), seconds: 3, generator: &generator)
        #expect(drops.count == 100)
        #expect(drops.map(\.emoji) == stoolRainEmojis(form: .soft, count: 100, isReduceMotionEnabled: false))
        for drop in drops {
            #expect(drop.delaySeconds >= 0)
            #expect(drop.fallSeconds > 0)
            #expect(drop.delaySeconds + drop.fallSeconds <= 3)
            #expect((0...1).contains(drop.horizontalPosition))
        }
    }

    /// 雨を止める時は、止めようとした雨を降らせている時だけ止める (前の雨の終わりで、続けて降らせた後の雨を止めない)。
    @Test func finishStopsOnlyTheSameRain() throws {
        let center = StoolRainCenter()
        center.start(form: .banana)
        let firstRain = try #require(center.rain)
        center.start(form: .hard)
        let secondRain = try #require(center.rain)
        center.finish(rainID: firstRain.id)
        #expect(center.rain == secondRain)
        center.finish(rainID: secondRain.id)
        #expect(center.rain == nil)
        // 降り終わった後も、最後に降らせ始めた雨と回数は残る (UI テストの印が読む)
        #expect(center.lastStartedRain == secondRain)
        #expect(center.startedRainCount == 2)
    }

    /// 絵文字の種類は、最初に出てきた順に 1 つずつつなぐ。
    @Test func emojiKindsKeepFirstAppearanceOrder() {
        #expect(stoolRainEmojiKinds(emojis: ["💩", "🍌", "💩", "🍌"]) == "💩🍌")
        #expect(stoolRainEmojiKinds(emojis: ["💩", "💩"]) == "💩")
        #expect(stoolRainEmojiKinds(emojis: []) == "")
    }
}
