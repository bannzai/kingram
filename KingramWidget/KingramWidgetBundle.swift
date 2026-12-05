import OSLog
import SwiftData
import SwiftUI
import WidgetKit

/// Widget が記録を読めなかった時に書き出すログ
private let kingramWidgetLogger = Logger(subsystem: "com.bannzai.kingram", category: "widget")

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
        KingramWidgetContentView(entry: entry, family: family)
    }
}

/// Widget のタイムラインを作る。記録は App Group の保存データから、調整値は同梱の値と共有の上書きから読み、菌の画面と同じ関数で求める。
/// WidgetKit がメインスレッド以外から呼ぶため nonisolated にし、記録を読む処理はメインアクターに移して行う。
nonisolated struct KingramWidgetProvider: TimelineProvider {
    /// Widget を選ぶ画面などで、中身を読み終える前に出す仮の中身 (菌のいない腸と記録をうながす文)
    func placeholder(in context: Context) -> KingramWidgetEntry {
        // bacteriumScale 1: 菌を描かないため使わない値
        KingramWidgetEntry(date: .now, rows: [], drawnBacteria: [], hasMeal: false, bacteriumScale: 1)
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
            completion(loadKingramWidgetTimeline(now: .now))
        }
    }
}

/// 端末の記録と調整値を読み、`now` からの Widget のタイムラインを返す。読めなかった時はログに残し、記録が無い時と同じ空の腸を出して 30 分後に読み直してもらう
func loadKingramWidgetTimeline(now: Date) -> Timeline<KingramWidgetEntry> {
    do {
        let context = try makeModelContainer(isStoredInMemoryOnly: false).mainContext
        return kingramWidgetTimeline(
            now: now,
            meals: try context.fetch(FetchDescriptor<MealRecord>()),
            stools: try context.fetch(FetchDescriptor<StoolRecord>()),
            calendar: .current,
            master: .bundled,
            tuning: try loadTuning()
        )
    } catch {
        kingramWidgetLogger.error("Widget の中身を読めない: \(error)")
        // 30 分: 失敗が 1 日続いても 48 回で、WidgetKit が 1 日に許す読み直しの目安 (40〜70 回。Apple の「Keeping a widget up to date」) の内に収まり、一時的な失敗から早めに戻れる間隔
        // bacteriumScale 1: 菌を描かないため使わない値
        return Timeline(
            entries: [KingramWidgetEntry(date: now, rows: [], drawnBacteria: [], hasMeal: false, bacteriumScale: 1)],
            policy: .after(now.addingTimeInterval(30 * 60))
        )
    }
}
