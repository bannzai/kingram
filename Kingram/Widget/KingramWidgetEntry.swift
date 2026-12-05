import Foundation
import OSLog
import SwiftData
import WidgetKit

/// Widget が記録を読めなかった時に書き出すログ
private let kingramWidgetLogger = Logger(subsystem: "com.bannzai.kingram", category: "widget")

/// きんぐらむの Widget の種類の名前。アプリが描き直しを頼む時 (`WidgetCenter.reloadTimelines(ofKind:)`) と Widget の設定で同じ値を使う
let kingramWidgetKind = "KingramWidget"

/// Widget が 1 つの時刻に描く中身。今日集めた菌を、菌の画面の「今日」と同じ計算で求めたもの。
/// WidgetKit がメインスレッド以外から扱うため nonisolated にする。
nonisolated struct KingramWidgetEntry: TimelineEntry {
    /// この中身を出し始める時刻
    let date: Date
    /// 今日集めた菌ごとの数 (匹)。菌の画面の一覧と同じ行 (`bacteriumCountRows`)
    let rows: [(bacterium: Bacterium, count: Int)]
    /// 腸の中に描く菌。1 要素が 1 匹 (`drawnBacteria` で上限まで減らしたもの)
    let drawnBacteria: [Bacterium]
    /// 今日食べたものの記録が 1 件でもあるか。無い時は記録をうながす文を出す
    let hasMeal: Bool
    /// 菌の大きさの倍率 (調整値の「Widget の菌の大きさ」)
    let bacteriumScale: Double
}

/// `date` の日の記録から、Widget がその時刻に描く中身を返す。数は菌の画面の「今日」(`BacteriaPeriod.today`) と同じ関数で求める。
func kingramWidgetEntry(date: Date, meals: [MealRecord], stools: [StoolRecord], calendar: Calendar, master: Master, tuning: Tuning) -> KingramWidgetEntry {
    let interval = BacteriaPeriod.today.interval(now: date, calendar: calendar)
    let rows = bacteriumCountRows(collected: collectedBacteria(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning), master: master)
    return KingramWidgetEntry(
        date: date,
        rows: rows,
        drawnBacteria: drawnBacteria(rows: rows, limit: tuning.widgetDrawnBacteriaLimit),
        hasMeal: hasMeal(meals: meals, interval: interval),
        bacteriumScale: tuning.widgetBacteriumScale
    )
}

/// Widget のタイムライン。今の時刻の中身と、明日の 0 時の中身 (日付が変わった時に描き直すため) を並べ、明日の 0 時の後に読み直してもらう。
/// 明日の 0 時の中身は、0 時を今として同じ計算で求める (その日の記録はまだ無いため、空の腸になる)。
func kingramWidgetTimeline(now: Date, meals: [MealRecord], stools: [StoolRecord], calendar: Calendar, master: Master, tuning: Tuning) -> Timeline<KingramWidgetEntry> {
    let startOfTomorrow = BacteriaPeriod.today.interval(now: now, calendar: calendar).end
    return Timeline(
        entries: [now, startOfTomorrow].map { kingramWidgetEntry(date: $0, meals: meals, stools: stools, calendar: calendar, master: master, tuning: tuning) },
        policy: .after(startOfTomorrow)
    )
}

/// Widget に出す短い文。今日食べたものの記録が無い時は記録をうながす文 (菌の画面と同じ文)、記録はあるが集まった菌が無い時はその旨を返す。腸に菌を描く時は nil
func kingramWidgetMessage(entry: KingramWidgetEntry) -> String? {
    if !entry.hasMeal {
        return noMealMessage
    }
    return entry.rows.isEmpty ? "今日集まった菌はまだいません" : nil
}

/// 菌のいない腸と記録をうながす文を出す中身。記録を読み終える前と、読めなかった時に出す。WidgetKit がメインスレッド以外から呼ぶ仮の中身 (`placeholder`) にも使うため nonisolated にする
nonisolated func kingramWidgetEmptyEntry(date: Date) -> KingramWidgetEntry {
    // bacteriumScale 1: 菌を描かないため使わない値
    KingramWidgetEntry(date: date, rows: [], drawnBacteria: [], hasMeal: false, bacteriumScale: 1)
}

/// 記録の入れ物 (`makeContainer`) と調整値 (`loadTuningValue`) を読み、`now` からの Widget のタイムラインを返す。
/// 読めなかった時はログに残し、空の腸 (`kingramWidgetEmptyEntry`) を出して 30 分後に読み直してもらう。
// 既定値: Widget は端末の App Group の保存データ・端末の時間帯の暦・同梱のデータと調整値で描くため (テストはメモリの中の入れ物と失敗する関数を渡す)
func loadKingramWidgetTimeline(
    now: Date,
    makeContainer: @MainActor () throws -> ModelContainer = { try makeModelContainer(isStoredInMemoryOnly: false) },
    loadTuningValue: @MainActor () throws -> Tuning = { try loadTuning() },
    calendar: Calendar = .current,
    master: Master = .bundled
) -> Timeline<KingramWidgetEntry> {
    do {
        recordKingramWidgetDiagnostic(step: "記録を読み始めた")
        // 入れ物を読み終えるまで手放さない。入れ物だけが先に解放されると、残った mainContext で読む時に止まるため (simtunnel の Simulator の Widget で、読み始めた後に経過が途切れた)
        let container = try makeContainer()
        return kingramWidgetTimeline(
            now: now,
            meals: try container.mainContext.fetch(FetchDescriptor<MealRecord>()),
            stools: try container.mainContext.fetch(FetchDescriptor<StoolRecord>()),
            calendar: calendar,
            master: master,
            tuning: try loadTuningValue()
        )
    } catch {
        kingramWidgetLogger.error("Widget の中身を読めない: \(error)")
        recordKingramWidgetDiagnostic(step: "読めない: \(error)")
        // 30 分: 失敗が 1 日続いても 48 回で、WidgetKit が 1 日に許す読み直しの目安 (40〜70 回。Apple の「Keeping a widget up to date」) の内に収まり、一時的な失敗から早めに戻れる間隔
        return Timeline(entries: [kingramWidgetEmptyEntry(date: now)], policy: .after(now.addingTimeInterval(30 * 60)))
    }
}
