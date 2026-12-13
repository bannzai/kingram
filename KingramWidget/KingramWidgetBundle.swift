import SwiftUI
import WidgetKit

/// きんぐらむの Widget の入口。Widget は今日集めた菌の Widget 1 つ
@main
struct KingramWidgetBundle: WidgetBundle {
    /// 並べる Widget
    var body: some Widget {
        KingramWidget()
    }
}

/// 今日集めた菌が腸の中に散らばった止め絵を出す Widget。大きさは小と中
struct KingramWidget: Widget {
    /// Widget の設定
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kingramWidgetKind, provider: KingramWidgetProvider()) { entry in
            KingramWidgetFamilyView(entry: entry)
                .containerBackground(Color(.systemBackground), for: .widget)
        }
        .configurationDisplayName("今日の菌")
        .description("今日集めた菌が腸の中に集まる様子を見られます")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// 置かれた Widget の大きさを読み、その大きさの中身を出す
struct KingramWidgetFamilyView: View {
    /// 描く中身
    let entry: KingramWidgetEntry
    /// 置かれた Widget の大きさ
    @Environment(\.widgetFamily) private var family

    /// 大きさに合わせた中身
    var body: some View {
        // 開発者メニューで描いたところまで進んだかを確かめるため (開発者メニューのあるビルドだけ)
        let _ = recordKingramWidgetDiagnostic(step: "描く: \(family) 菌 \(entry.drawnBacteria.count) 匹")
        KingramWidgetContentView(entry: entry, family: family)
    }
}

/// Widget のタイムラインを作る。記録は App Group の保存データから、調整値は同梱の値と共有の上書きから読み、菌の画面と同じ関数で求める。
/// WidgetKit がメインスレッド以外から呼ぶため nonisolated にし、記録を読む処理はメインアクターに移して行う。
nonisolated struct KingramWidgetProvider: TimelineProvider {
    /// Widget を選ぶ画面などで、中身を読み終える前に出す仮の中身 (菌のいない腸と記録をうながす文)
    func placeholder(in context: Context) -> KingramWidgetEntry {
        kingramWidgetEmptyEntry(date: .now)
    }

    /// Widget を選ぶ画面に出す中身。今の時刻の中身を返す
    func getSnapshot(in context: Context, completion: @escaping @Sendable (KingramWidgetEntry) -> Void) {
        Task { @MainActor in
            completion(loadKingramWidgetTimeline(now: .now).entries[0])
        }
    }

    /// 今の時刻と明日の 0 時の中身を並べたタイムラインを返す
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<KingramWidgetEntry>) -> Void) {
        Task { @MainActor in
            let timeline = loadKingramWidgetTimeline(now: .now)
            recordKingramWidgetDiagnostic(step: "タイムラインを返す: 今の菌 \(timeline.entries[0].drawnBacteria.count) 匹")
            completion(timeline)
        }
    }
}
