import Combine
import SwiftData
import SwiftUI

/// 菌の画面。集めた菌が腸の形の中で種類ごとの色と形で動き、下に菌ごとの多さの棒と、うんちで菌が旅立ったかを出す。今日と 1 週間を切り替えられる。
/// 菌の個数は数字で出さない (issue #121)。
struct BacteriaScreen: View {
    /// アプリ全体が見る調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 視差効果を減らす設定 (Reduce Motion)。真の時は菌を動かさない
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 食べたものの記録の全部
    @Query private var meals: [MealRecord]
    /// うんちの記録の全部
    @Query private var stools: [StoolRecord]
    /// 見ている期間。開いた時は今日
    @State private var period: BacteriaPeriod = .today
    /// 期間を決める今の時刻。画面が出た時・アプリが前に戻った時・日付が変わった時に読み直す (開いたまま 0 時をまたいでも前の日を今日として出さないため)
    @State private var now: Date = .now
    /// アプリが前に出ているか
    @Environment(\.scenePhase) private var scenePhase

    /// 同梱のデータ。画面を出すたびに読み直さないよう、最初に使う時に 1 回だけ読む
    private static let master: Master = {
        do {
            return try loadBundledJSON(type: Master.self, resource: "Master")
        } catch {
            // 同梱の Master.json は、アプリの作りが正しければ必ず読める。読めない時は作りの誤りなので止める
            fatalError("同梱のデータを読めない: \(error)")
        }
    }()

    /// 上に期間の切り替え、真ん中に腸、下に菌ごとの多さの一覧
    var body: some View {
        let tuning = tuningStore.tuning
        let interval = period.interval(now: now, calendar: .current)
        let rows = bacteriumCountRows(
            collected: collectedBacteria(meals: meals, stools: stools, interval: interval, master: Self.master, tuning: tuning),
            master: Self.master
        )
        VStack(spacing: 0) {
            Picker("期間", selection: $period) {
                ForEach(BacteriaPeriod.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bacteria_period")
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            // 描く菌は画面を作る時に 1 回だけ求める。揺らすための描き直し (毎フレーム) のたびに求め直さないため
            let drawn = drawnBacteria(rows: rows, limit: tuning.drawnBacteriaLimit)
            TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { timeline in
                GutCanvas(
                    bacteria: drawn,
                    bacteriumScale: tuning.bacteriumScale,
                    wiggleSecondsLowerBound: tuning.wiggleSecondsLowerBound,
                    wiggleSecondsUpperBound: tuning.wiggleSecondsUpperBound,
                    time: timeline.date.timeIntervalSinceReferenceDate,
                    reduceMotion: reduceMotion
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)

            // 余白と角丸は見本の `.card` (角丸 14px・内側 上下 10px 左右 14px・下 9px) を 4 の刻みに寄せた
            VStack(spacing: 8) {
                if !hasMeal(meals: meals, interval: interval) {
                    Text(noMealMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("bacteria_empty_message")
                } else if rows.isEmpty {
                    Text("この期間に集まった菌はまだいません")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("bacteria_no_bacteria_message")
                } else {
                    // 棒の長さの基準 (期間で最も多い菌)。行ごとに求め直さないよう、一覧で 1 回だけ求める
                    // この分岐では rows は空でないため、0 には落ちない。落ちても、0 は bacteriumAmountFraction が割り算をせず棒を塗らない値
                    let maxCount = rows.map(\.count).max() ?? 0
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 4) {
                        ForEach(rows, id: \.bacterium.id) { row in
                            // 2pt: 菌の名前と、その下の多さの棒を 1 つの行に見せる間隔
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(bacteriumColor(colorHex: row.bacterium.colorHex))
                                        .frame(width: 8, height: 8)
                                    Text(row.bacterium.name)
                                        .font(.caption)
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                        // 0.8: 幅の狭い iPhone (幅 375pt) で「フィーカリバクテリウム」(11 文字) を 2 列の 1 列に収めるため
                                        .minimumScaleFactor(0.8)
                                    Spacer(minLength: 0)
                                }
                                // 16pt: 色の丸 (8pt) と間 (8pt) の分だけ下げ、棒を菌の名前の左端からそろえる
                                BacteriumAmountBar(fraction: bacteriumAmountFraction(count: row.count, maxCount: maxCount), color: bacteriumColor(colorHex: row.bacterium.colorHex))
                                    .padding(.leading, 16)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("bacteria_count_\(row.bacterium.id)")
                        }
                    }
                }
                if hasStool(stools: stools, interval: interval) {
                    Text(
                        bacteriaDepartureText(
                            period: period,
                            departedCount: departedBacteriaCount(meals: meals, stools: stools, interval: interval, master: Self.master, tuning: tuning)
                        )
                    )
                    .font(.caption.bold())
                    .foregroundStyle(Palette.stool)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("bacteria_departed")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppTab.bacteria.title)
        .onAppear { now = .now }
        .onChange(of: scenePhase) { _, newScenePhase in
            now = weekReferenceDateAfterScenePhaseChange(current: now, scenePhase: newScenePhase, now: .now)
        }
        .onReceive(bacteriaDayChangedPublisher(notificationCenter: .default, currentDate: { .now })) { date in
            now = date
        }
    }
}

/// 期間 `period` にうんちがあった時の、菌の画面の 1 行の文。旅立った菌の数 `departedCount` は数字で出さず、旅立ったかどうかだけを出す (issue #121)。
/// 集めた菌より前のうんちのように 1 匹も旅立たなかった時は、旅立ったと書かない
func bacteriaDepartureText(period: BacteriaPeriod, departedCount: Int) -> String {
    let periodName = period == .today ? "今日" : "この 1 週間"
    return departedCount > 0 ? "\(periodName)のうんちで 菌が旅立った" : "\(periodName)のうんちで 旅立った菌はいません"
}

/// 端末の日付が変わった時 (`NSCalendarDayChanged`) に、その時の時刻 (`currentDate` が返す値) をメインのスレッドで読んで流す。
/// 通知はメインではないスレッドから届くことがある (2026-12-21 のクラッシュの記録。issue #176)。`currentDate` はメインのスレッドでだけ呼ぶ。
/// 菌の画面が開いたまま 0 時をまたいだ時に、期間を読み直すために使う。
func bacteriaDayChangedPublisher(notificationCenter: NotificationCenter, currentDate: @escaping () -> Date) -> AnyPublisher<Date, Never> {
    notificationCenter.publisher(for: .NSCalendarDayChanged)
        .receive(on: RunLoop.main)
        .map { _ in currentDate() }
        .eraseToAnyPublisher()
}

#Preview {
    BacteriaScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
