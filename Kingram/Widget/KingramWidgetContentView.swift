import SwiftUI
import WidgetKit

/// 中の大きさの Widget の一覧に出す菌の種類の数。中の Widget の高さ (約 170pt) から見出しと合計の 2 段を除いた高さに、1 行 16pt ほどの行が収まる数
let kingramWidgetListedBacteriumCount = 4

/// Widget の中身。小は今日集めた菌の合計と腸の絵、中は腸の絵の横に合計と多い順の菌の一覧を出す。
/// 背景は Widget の設定 (`containerBackground`) が敷くため、ここでは敷かない。
struct KingramWidgetContentView: View {
    /// 描く中身
    let entry: KingramWidgetEntry
    /// Widget の大きさ。小 (`systemSmall`) と中 (`systemMedium`) を描き分け、ほかの大きさは小と同じに描く
    let family: WidgetFamily

    /// 大きさに合わせた中身
    var body: some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 12) {
                gut
                    .aspectRatio(gutCanvasSize.width / gutCanvasSize.height, contentMode: .fit)
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日集めた菌")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                    total
                    if let message = kingramWidgetMessage(entry: entry) {
                        Text(message)
                            .font(.caption2)
                            .foregroundStyle(Color.secondary)
                    } else {
                        ForEach(kingramWidgetListedRows(rows: entry.rows), id: \.bacterium.id) { row in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(bacteriumColor(colorHex: row.bacterium.colorHex))
                                    .frame(width: 8, height: 8)
                                Text(row.bacterium.name)
                                    .font(.caption2)
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(row.count)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Color.primary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            VStack(alignment: .leading, spacing: 2) {
                total
                gut
                    .overlay {
                        if let message = kingramWidgetMessage(entry: entry) {
                            Text(message)
                                .font(.caption2.bold())
                                .foregroundStyle(Color.primary)
                                .multilineTextAlignment(.center)
                                .padding(6)
                                .background(Color(.systemBackground).opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
            }
        }
    }

    /// 腸の絵。止め絵にするため、揺れの往復の真ん中で止めて描く
    private var gut: some View {
        GutCanvas(
            bacteria: entry.drawnBacteria,
            bacteriumScale: entry.bacteriumScale,
            // 0: 揺らさない (`reduceMotion` が真) ため、往復の秒数は使わない
            wiggleSecondsLowerBound: 0,
            wiggleSecondsUpperBound: 0,
            time: 0,
            reduceMotion: true
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 今日集めた菌の合計 (一覧の数の和。菌の画面の上の合計と同じ数)
    private var total: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(entry.rows.map(\.count).reduce(0, +))")
                .font(.title3.bold())
                .foregroundStyle(Color.primary)
            Text("匹")
                .font(.caption2)
                .foregroundStyle(Color.secondary)
        }
    }
}

/// 中の Widget の一覧に出す行を、数の多い順に `kingramWidgetListedBacteriumCount` 行まで返す。数が同じ菌は `rows` の順 (同梱のデータの菌の順) に並べる。
func kingramWidgetListedRows(rows: [(bacterium: Bacterium, count: Int)]) -> [(bacterium: Bacterium, count: Int)] {
    Array(
        rows.enumerated()
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .map(\.element)
            .prefix(kingramWidgetListedBacteriumCount)
    )
}
