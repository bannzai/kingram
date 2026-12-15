import SwiftUI

/// 並べたものの中で `count` がどれだけ多いかを、最も多いもの (`maxCount`) を 1 とした 0〜1 の割合で返す。
/// 菌の個数を数字で出さずに、多い・少ないを棒の長さで見せるために使う。`maxCount` が 0 以下の時と `count` が 0 以下の時は 0、`count` が `maxCount` を超える時は 1 にする。
func bacteriumAmountFraction(count: Int, maxCount: Int) -> Double {
    guard maxCount > 0, count > 0 else { return 0 }
    return min(1, Double(count) / Double(maxCount))
}

/// 集めた菌の多さを、並べたものの中の最も多いものを満たした長さとする横の棒で見せる。個数は数字で出さない (issue #121)。
/// 0 の時は中身を塗らず、灰色の溝だけを出す。読み上げは置かない (並べた行の名前と一緒に読み上げると個数に聞こえるため、多さは見た目だけで伝える)
struct BacteriumAmountBar: View {
    /// 棒を塗る割合 (0〜1)。`bacteriumAmountFraction(count:maxCount:)` で求める
    let fraction: Double
    /// 棒の色
    let color: Color

    /// 溝の上に、幅の `fraction` だけ塗った棒
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.empty)
                if fraction > 0 {
                    // 4pt: 割合がごく小さい時も、塗った棒が溝の丸い端に埋もれず見える最小の長さ
                    Capsule().fill(color).frame(width: max(4, geometry.size.width * fraction))
                }
            }
        }
        // 4pt: 一覧の 1 行 (文字 11〜12pt) の下に置いて、行の高さをほとんど変えずに長さを見分けられる太さ
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}
