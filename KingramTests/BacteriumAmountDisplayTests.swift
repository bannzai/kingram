import Testing

@testable import Kingram

/// 菌の個数を数字で出さずに見せる表示 (issue #121) のテスト。多さの棒の割合と、お通じで旅立った行の文を確かめる。
struct BacteriumAmountDisplayTests {
    /// 最も多いものを 1 とした割合になる。最も多いものはちょうど 1、半分は 0.5。
    @Test func fractionIsRelativeToTheMaximum() {
        #expect(bacteriumAmountFraction(count: 10, maxCount: 10) == 1)
        #expect(bacteriumAmountFraction(count: 5, maxCount: 10) == 0.5)
        #expect(bacteriumAmountFraction(count: 1, maxCount: 4) == 0.25)
    }

    /// 0 の菌は塗らない (0)。1 だけでも 0 より大きい (少しでも集めた菌は棒が見える)。
    @Test func zeroCountIsEmptyAndOneIsNot() {
        #expect(bacteriumAmountFraction(count: 0, maxCount: 10) == 0)
        #expect(bacteriumAmountFraction(count: 1, maxCount: 10) > 0)
    }

    /// 最も多いものが 0 以下 (全部 0・並べるものが無い) の時は、割り算をせず 0。負の数も 0。
    @Test func nonPositiveMaximumOrCountGivesZero() {
        #expect(bacteriumAmountFraction(count: 0, maxCount: 0) == 0)
        #expect(bacteriumAmountFraction(count: 3, maxCount: 0) == 0)
        #expect(bacteriumAmountFraction(count: -1, maxCount: 10) == 0)
    }

    /// 最も多いものより多い数を渡しても 1 を超えない (棒が溝からはみ出さない)。
    @Test func countAboveTheMaximumIsClampedToOne() {
        #expect(bacteriumAmountFraction(count: 11, maxCount: 10) == 1)
    }

    /// 旅立った菌がいる時は、期間の名前と旅立ったことだけを出し、数字を出さない。
    @Test func departureTextHasNoCount() {
        #expect(bacteriaDepartureText(period: .today, departedCount: 12) == "今日のお通じで 菌が旅立った")
        #expect(bacteriaDepartureText(period: .week, departedCount: 1) == "この 1 週間のお通じで 菌が旅立った")
        #expect(!bacteriaDepartureText(period: .today, departedCount: 12).contains("12"))
    }

    /// 1 匹も旅立たなかった時 (集めた菌より前のお通じ) は、旅立ったと書かない。
    @Test func departureTextWithoutDepartedBacteria() {
        #expect(bacteriaDepartureText(period: .today, departedCount: 0) == "今日のお通じで 旅立った菌はいません")
        #expect(bacteriaDepartureText(period: .week, departedCount: 0) == "この 1 週間のお通じで 旅立った菌はいません")
    }

    /// フォロー中の腸のお通じの知らせは、旅立った菌がいれば旅立ったことだけを書き、数字を出さない。
    @Test func stoolNoticeTextWithDepartedBacteriaHasNoCount() {
        #expect(stoolNoticeText(departedCount: 12) == "フォロー中の腸でお通じ\n菌たちが旅立った")
        #expect(stoolNoticeText(departedCount: 1) == "フォロー中の腸でお通じ\n菌たちが旅立った")
    }

    /// 旅立った菌が 0 匹の知らせは、お通じがあったことだけを書き、旅立ったと書かない。
    @Test func stoolNoticeTextWithoutDepartedBacteria() {
        #expect(stoolNoticeText(departedCount: 0) == "フォロー中の腸でお通じ")
    }

    /// ふりかえりの丸は、週で最も多い日が 30pt、半分の日が 20pt。少ない日ほど小さいが 10pt より小さくならない。
    @Test func reviewDotDiameterGrowsWithTheAmount() {
        #expect(reviewBacteriaDotDiameter(count: 10, maxCount: 10) == 30)
        #expect(reviewBacteriaDotDiameter(count: 5, maxCount: 10) == 20)
        #expect(reviewBacteriaDotDiameter(count: 1, maxCount: 100) > 10)
        #expect(reviewBacteriaDotDiameter(count: 1, maxCount: 100) < reviewBacteriaDotDiameter(count: 2, maxCount: 100))
        #expect(reviewBacteriaDotDiameter(count: 0, maxCount: 0) == 10)
    }
}
