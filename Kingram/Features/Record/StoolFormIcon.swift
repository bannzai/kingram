import SwiftUI

extension StoolForm {
    /// 記録の画面の選択肢と行に出す名前
    var title: String {
        switch self {
        case .pellets: "コロコロ"
        case .hard: "かたい"
        case .banana: "バナナ"
        case .soft: "やわらか"
        case .watery: "水っぽい"
        }
    }
}

/// お通じの形の絵。承認済みの見本 (`documents/design/mock-2026-12-04/index.html` の `TYPES`) の 26 × 24 の絵を同じ座標で描く。
struct StoolFormIcon: View {
    /// 描くお通じの形
    let form: StoolForm
    /// 絵の色
    let color: Color

    /// 見本と同じ 26 × 24 の絵
    var body: some View {
        Canvas { context, _ in
            switch form {
            case .pellets:
                for (x, y) in [(7.0, 13.0), (14.0, 9.0), (19.0, 15.0)] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(color))
                }
            case .hard:
                context.fill(Path(roundedRect: CGRect(x: 3, y: 8, width: 20, height: 9), cornerRadius: 3), with: .color(color))
            case .banana:
                var path = Path()
                path.move(to: CGPoint(x: 4, y: 9))
                path.addQuadCurve(to: CGPoint(x: 23, y: 9), control: CGPoint(x: 13, y: 21))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            case .soft:
                context.fill(Path(ellipseIn: CGRect(x: 4, y: 9, width: 10, height: 8)), with: .color(color))
                context.fill(Path(ellipseIn: CGRect(x: 13, y: 8, width: 10, height: 8)), with: .color(color))
            case .watery:
                var path = Path()
                path.move(to: CGPoint(x: 3, y: 15))
                path.addQuadCurve(to: CGPoint(x: 13, y: 15), control: CGPoint(x: 8, y: 9))
                path.addQuadCurve(to: CGPoint(x: 23, y: 15), control: CGPoint(x: 18, y: 21))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
        }
        .frame(width: 26, height: 24)
        .accessibilityHidden(true)
    }
}
