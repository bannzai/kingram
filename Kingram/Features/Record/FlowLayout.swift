import SwiftUI

/// 子を左から並べ、幅に収まらない子を次の行へ送る並べ方。食べたものの行の、育菌・補菌の印と菌の札に使う。
struct FlowLayout: Layout {
    /// 横と縦の子の間隔 (pt)
    var spacing: CGFloat

    /// 提案された幅で折り返した時の大きさを返す
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 幅の提案が無い時は折り返さず 1 行に並べた大きさを返すため、無限の幅とみなす
        let frames = childFrames(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        // 0: 子が無い時は何も描かないため、大きさを持たない
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    /// 子を折り返した位置に置く
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, childFrames(maxWidth: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    /// 幅 `maxWidth` で折り返した時の、子ごとの枠 (左上を原点にした座標) を子の順に返す
    private func childFrames(maxWidth: CGFloat, subviews: Subviews) -> [CGRect] {
        var frames: [CGRect] = []
        var origin = CGPoint.zero
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if origin.x > 0, origin.x + size.width > maxWidth {
                origin = CGPoint(x: 0, y: origin.y + lineHeight + spacing)
                lineHeight = 0
            }
            frames.append(CGRect(origin: origin, size: size))
            origin.x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}
