import SwiftUI

/// 菌の画面の腸の形の 1 区間。承認済みの見本 (`documents/design/mock-2026-12-04/index.html` の `GUT_D`) の座標 (幅 292・高さ 400) で表す。
enum GutSegment {
    /// `from` から `to` への直線
    case line(from: CGPoint, to: CGPoint)
    /// `center` を中心にした半径 `gutBendRadius` の半円。`startDegrees` から `sweepDegrees` だけ回る (正の向きは画面上の時計回り)
    case bend(center: CGPoint, startDegrees: Double, sweepDegrees: Double)

    /// 区間の長さ
    var length: Double {
        switch self {
        case .line(let from, let to): hypot(to.x - from.x, to.y - from.y)
        case .bend(_, _, let sweepDegrees): abs(sweepDegrees) * .pi / 180 * gutBendRadius
        }
    }

    /// 区間の始まりから `fraction` (0〜1) だけ進んだ点を返す。
    func point(fraction: Double) -> CGPoint {
        switch self {
        case .line(let from, let to):
            return CGPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
        case .bend(let center, let startDegrees, let sweepDegrees):
            let radians = (startDegrees + sweepDegrees * fraction) * .pi / 180
            return CGPoint(x: center.x + cos(radians) * gutBendRadius, y: center.y + sin(radians) * gutBendRadius)
        }
    }
}

/// 腸の折り返しの半円の半径。見本の `GUT_D` の `a36 36` に合わせた
let gutBendRadius: Double = 36

/// 腸の形を、入口から出口への順の区間で表したもの。見本の `GUT_D` (`M54 44 H222 a36 36 0 0 1 0 72 H66 a36 36 0 0 0 0 72 …`) を区間に分けた。
let gutSegments: [GutSegment] = [
    .line(from: CGPoint(x: 54, y: 44), to: CGPoint(x: 222, y: 44)),
    .bend(center: CGPoint(x: 222, y: 80), startDegrees: -90, sweepDegrees: 180),
    .line(from: CGPoint(x: 222, y: 116), to: CGPoint(x: 66, y: 116)),
    .bend(center: CGPoint(x: 66, y: 152), startDegrees: -90, sweepDegrees: -180),
    .line(from: CGPoint(x: 66, y: 188), to: CGPoint(x: 222, y: 188)),
    .bend(center: CGPoint(x: 222, y: 224), startDegrees: -90, sweepDegrees: 180),
    .line(from: CGPoint(x: 222, y: 260), to: CGPoint(x: 66, y: 260)),
    .bend(center: CGPoint(x: 66, y: 296), startDegrees: -90, sweepDegrees: -180),
    .line(from: CGPoint(x: 66, y: 332), to: CGPoint(x: 232, y: 332)),
]

/// 腸の形を描く範囲の大きさ (見本の座標)。見本の viewBox (292 × 400) の幅と、腸の太さの分を含めた下端 (332 + 58 / 2 = 361) に余白を足した高さ
let gutCanvasSize = CGSize(width: 292, height: 372)

/// 腸の外側の線の太さ。見本の `stroke-width="58"`
let gutOuterWidth: Double = 58
/// 腸の内側の線の太さ。見本の `stroke-width="50"`
let gutInnerWidth: Double = 50
/// 菌を腸の線から上下左右にずらす幅の最大 (片側)。見本の `(r() - 0.5) * 30` に合わせた
let gutBacteriumScatter: Double = 15

/// 腸の入口から `fraction` (0〜1。腸の全長に対する割合) だけ進んだ点を、見本の座標で返す。範囲外の値は 0〜1 に収める。
func gutPoint(fraction: Double) -> CGPoint {
    var remaining = min(max(fraction, 0), 1) * gutSegments.map(\.length).reduce(0, +)
    for segment in gutSegments {
        if remaining <= segment.length {
            return segment.point(fraction: segment.length == 0 ? 0 : remaining / segment.length)
        }
        remaining -= segment.length
    }
    return gutSegments[gutSegments.count - 1].point(fraction: 1)
}

/// 腸の形の線を、見本の座標で返す。
func gutPath() -> Path {
    var path = Path()
    for segment in gutSegments {
        switch segment {
        case .line(let from, let to):
            if path.isEmpty {
                path.move(to: from)
            }
            path.addLine(to: to)
        case .bend(let center, let startDegrees, let sweepDegrees):
            path.addRelativeArc(center: center, radius: gutBendRadius, startAngle: .degrees(startDegrees), delta: .degrees(sweepDegrees))
        }
    }
    return path
}

/// 腸の中の 1 匹の、時刻 `time` (秒) での揺れ。見本の `@keyframes wig` (位置 (-3, 2)・-14° から (4, -4)・16° へ行き来する) に合わせる。
///
/// `roundTripSeconds` 秒で 1 往復し、`phase` (0〜1) で往復のどこから始めるかをずらす。
/// `reduceMotion` が真の時 (視差効果を減らす設定) と `roundTripSeconds` が 0 以下の時は、時刻によらず往復の真ん中で止める。
func bacteriumWiggle(time: Double, roundTripSeconds: Double, phase: Double, reduceMotion: Bool) -> (offset: CGSize, degrees: Double) {
    // 0.5: 往復の真ん中。止める時に、見本の揺れの両端のどちらにも寄せないため
    let progress = reduceMotion || roundTripSeconds <= 0 ? 0.5 : (1 - cos(2 * .pi * (time / roundTripSeconds + phase))) / 2
    return (CGSize(width: -3 + 7 * progress, height: 2 - 6 * progress), -14 + 30 * progress)
}

/// 0〜1 の乱数を、始めの `state` が同じなら毎回同じ並びで返す。描き直すたびに菌の位置が変わらないようにするため、見本の `rng` (mulberry32) と同じ式にした。
struct GutRandom {
    /// 次の乱数を求めるための内部の状態
    var state: UInt32

    /// 次の 0〜1 (1 を含まない) の乱数を返し、状態を進める。
    mutating func next() -> Double {
        state = state &+ 0x6D2B_79F5
        var t = (state ^ (state >> 15)) &* (1 | state)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }
}

/// 菌 1 匹の形を、`center` を中心に `degrees` だけ回して `context` に描く。`scale` は見本の基準の大きさに対する倍率。
/// 形の大きさは見本の `shape()` (球は半径 4、棒は 14 × 5.2、Y 字は長さ 6 の枝で太さ 3.4) に合わせた。
func drawGutBacterium(shape: BacteriumShape, color: Color, center: CGPoint, degrees: Double, scale: Double, context: GraphicsContext) {
    var context = context
    context.translateBy(x: center.x, y: center.y)
    context.rotate(by: .degrees(degrees))
    switch shape {
    case .coccus:
        context.fill(Path(ellipseIn: CGRect(x: -4 * scale, y: -4 * scale, width: 8 * scale, height: 8 * scale)), with: .color(color))
    case .rod:
        context.fill(
            Path(roundedRect: CGRect(x: -7 * scale, y: -2.6 * scale, width: 14 * scale, height: 5.2 * scale), cornerRadius: 2.6 * scale),
            with: .color(color)
        )
    case .branched:
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 6 * scale))
        path.addLine(to: .zero)
        path.addLine(to: CGPoint(x: -5 * scale, y: -6 * scale))
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: 5 * scale, y: -6 * scale))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3.4 * scale, lineCap: .round, lineJoin: .round))
    }
}

/// 腸の中の 1 匹の置き方。描く菌の並びの番号ごとに `GutRandom` から決め、同じ番号なら毎回同じ値になる (同じ記録なら同じ絵になる)。
struct GutBacteriumPlacement: Equatable {
    /// 置く点 (見本の座標)。腸の線の上の点から、上下左右に `gutBacteriumScatter` までずらした点
    var center: CGPoint
    /// 向き (度)
    var degrees: Double
    /// 1 往復の秒数を、調整値の下限 (0) から上限 (1) のどこにするか
    var wiggleSpeedFraction: Double
    /// 揺れの往復のどこから始めるか (0〜1)
    var wigglePhase: Double
}

/// 描く菌の並びの `index` 番目の置き方を返す。同じ `index` なら毎回同じ値を返す。
func gutBacteriumPlacement(index: Int) -> GutBacteriumPlacement {
    // 2654435761: 黄金比から作る乗数で、隣り合う番号の種を散らす (Knuth の乗法ハッシュ)。番号ごとに種を変え、描き直しても同じ番号の位置を変えないため (どの菌がその番号に来るかは数で変わる)
    var random = GutRandom(state: UInt32(truncatingIfNeeded: index &+ 1) &* 2_654_435_761)
    // 乱数を引く順 (線の上の点・横のずれ・縦のずれ・向き・往復の秒数・始める位置) は変えない。変えると同じ番号の菌の位置が変わるため
    let point = gutPoint(fraction: random.next())
    return GutBacteriumPlacement(
        center: CGPoint(
            x: point.x + (random.next() - 0.5) * 2 * gutBacteriumScatter,
            y: point.y + (random.next() - 0.5) * 2 * gutBacteriumScatter
        ),
        degrees: random.next() * 360,
        wiggleSpeedFraction: random.next(),
        wigglePhase: random.next()
    )
}

/// 腸の形と、その中の菌を描く面。菌の画面は時刻を進めて菌を揺らし、Widget は `reduceMotion` を真にして止め絵にする。
struct GutCanvas: View {
    /// 描く菌。1 要素が 1 匹
    let bacteria: [Bacterium]
    /// 菌の大きさの倍率 (見本の基準の大きさに対する倍率)
    let bacteriumScale: Double
    /// 菌が 1 往復する秒数の下限
    let wiggleSecondsLowerBound: Double
    /// 菌が 1 往復する秒数の上限
    let wiggleSecondsUpperBound: Double
    /// 揺れを決める時刻 (秒)
    let time: Double
    /// 真の時 (視差効果を減らす設定・Widget) は菌を揺れの往復の真ん中で止める
    let reduceMotion: Bool

    /// 見本の座標の腸を、面の大きさに収まるように縮めて真ん中に描く
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / gutCanvasSize.width, size.height / gutCanvasSize.height)
            context.translateBy(x: (size.width - gutCanvasSize.width * scale) / 2, y: (size.height - gutCanvasSize.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            // 色は見本の腸の外側 `#e7a99c` と内側 `#fbe1da`
            context.stroke(gutPath(), with: .color(Color(hex: 0xE7A99C)), style: StrokeStyle(lineWidth: gutOuterWidth, lineCap: .round, lineJoin: .round))
            context.stroke(gutPath(), with: .color(Color(hex: 0xFBE1DA)), style: StrokeStyle(lineWidth: gutInnerWidth, lineCap: .round, lineJoin: .round))
            for (index, bacterium) in bacteria.enumerated() {
                let placement = gutBacteriumPlacement(index: index)
                var bacteriumContext = context
                bacteriumContext.translateBy(x: placement.center.x, y: placement.center.y)
                bacteriumContext.rotate(by: .degrees(placement.degrees))
                let wiggle = bacteriumWiggle(
                    time: time,
                    roundTripSeconds: wiggleSecondsLowerBound + placement.wiggleSpeedFraction * (wiggleSecondsUpperBound - wiggleSecondsLowerBound),
                    phase: placement.wigglePhase,
                    reduceMotion: reduceMotion
                )
                drawGutBacterium(
                    shape: bacterium.shape,
                    color: bacteriumColor(colorHex: bacterium.colorHex),
                    center: CGPoint(x: wiggle.offset.width, y: wiggle.offset.height),
                    degrees: wiggle.degrees,
                    scale: bacteriumScale,
                    context: bacteriumContext
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// 同梱のデータの菌の色 ("#RRGGBB") を色にする。読めない時は補足の文字の色にする (同梱のデータのテストが形を確かめているため、出るのは作りの誤りの時だけ)。
func bacteriumColor(colorHex: String) -> Color {
    guard colorHex.hasPrefix("#"), let value = UInt32(colorHex.dropFirst(), radix: 16) else {
        return Color.secondary
    }
    return Color(hex: value)
}

/// 集めた菌を見る場所 (菌の画面・Widget) で、期間に食べたものの記録が無い時に出す、記録をうながす文
let noMealMessage = "食べたものを記録すると\nここに菌が集まります"
