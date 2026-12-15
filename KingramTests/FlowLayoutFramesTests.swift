import CoreGraphics
import Testing

@testable import Kingram

/// つながりの段の要素を折り返して並べる位置のテスト。
struct FlowLayoutFramesTests {
    /// 要素が無い時は枠も無い。
    @Test func emptySizesHaveNoFrames() {
        #expect(flowLayoutFrames(sizes: [], width: 100, spacing: 6).isEmpty)
    }

    /// 1 つだけの要素は、幅の真ん中に置く。
    @Test func singleElementIsCentered() {
        #expect(flowLayoutFrames(sizes: [CGSize(width: 40, height: 22)], width: 100, spacing: 6) == [CGRect(x: 30, y: 0, width: 40, height: 22)])
    }

    /// 幅ちょうどに収まる 2 つ (40 + 6 + 54 = 100) は同じ行に置き、左右の余りは 0。
    @Test func elementsFittingExactlyStayOnOneRow() {
        #expect(
            flowLayoutFrames(sizes: [CGSize(width: 40, height: 22), CGSize(width: 54, height: 22)], width: 100, spacing: 6) == [
                CGRect(x: 0, y: 0, width: 40, height: 22),
                CGRect(x: 46, y: 0, width: 54, height: 22),
            ])
    }

    /// 幅を 1 だけ超える 2 つ目 (40 + 6 + 55 = 101) は次の行へ折り返し、行の間を spacing 空け、各行を真ん中にそろえる。
    @Test func elementOverflowingByOneWrapsToNextRow() {
        #expect(
            flowLayoutFrames(sizes: [CGSize(width: 40, height: 22), CGSize(width: 55, height: 20)], width: 100, spacing: 6) == [
                CGRect(x: 30, y: 0, width: 40, height: 22),
                CGRect(x: 22.5, y: 28, width: 55, height: 20),
            ])
    }

    /// 1 つで幅を超える要素は、幅を行の幅に縮めてその要素だけの行に置き、前後の要素は別の行にする。
    @Test func elementWiderThanWidthTakesItsOwnRow() {
        #expect(
            flowLayoutFrames(sizes: [CGSize(width: 20, height: 10), CGSize(width: 150, height: 10), CGSize(width: 20, height: 10)], width: 100, spacing: 6) == [
                CGRect(x: 40, y: 0, width: 20, height: 10),
                CGRect(x: 0, y: 16, width: 100, height: 10),
                CGRect(x: 40, y: 32, width: 20, height: 10),
            ])
    }

    /// 幅が無限の時は折り返さず、左端から並べる。
    @Test func infiniteWidthPlacesFromLeftWithoutWrapping() {
        #expect(
            flowLayoutFrames(sizes: [CGSize(width: 40, height: 22), CGSize(width: 500, height: 22)], width: .infinity, spacing: 6) == [
                CGRect(x: 0, y: 0, width: 40, height: 22),
                CGRect(x: 46, y: 0, width: 500, height: 22),
            ])
    }
}
