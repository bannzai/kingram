import SwiftData
import SwiftUI

/// ふりかえりの画面。保存した記録を読み、直近 7 日の食物繊維の量・集めた菌・歩いた時間・お通じ・実感を日ごとに縦にそろえて並べる。
struct ReviewScreen: View {
    /// 食べたもの
    @Query private var meals: [MealRecord]
    /// 歩いた記録
    @Query private var walks: [WalkRecord]
    /// お通じ
    @Query private var stools: [StoolRecord]
    /// 実感
    @Query private var feelings: [FeelingRecord]
    /// アプリ全体が見る調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 並べる 7 日の末尾の日を決める時刻。画面を開いたまま日をまたいだ時と、アプリが前に戻った時に今の時刻へ更新し、記録が変わらなくても 7 日を今日に合わせる (健康への作用の画面と同じ)
    @State private var now: Date = .now
    /// アプリが前にあるか。前に戻った時に `now` を更新するために見る
    @Environment(\.scenePhase) private var scenePhase

    /// 今日で終わる 7 日のふりかえり
    var body: some View {
        ScrollView {
            ReviewWeekView(
                meals: meals,
                walks: walks,
                stools: stools,
                feelings: feelings,
                master: reviewMaster,
                tuning: tuningStore.tuning,
                today: now,
                calendar: .current
            )
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppTab.review.title)
        // 日付が変わった時 (0 時を過ぎた時・時計やタイムゾーンを変えた時) に iOS が送る通知
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = .now
        }
        .onChange(of: scenePhase) { _, phase in
            now = weekReferenceDateAfterScenePhaseChange(current: now, scenePhase: phase, now: .now)
        }
    }
}

/// ふりかえりの画面が読む同梱のデータ。最初に使う時に 1 回だけ読む。
private let reviewMaster: Master = {
    do {
        return try loadBundledJSON(type: Master.self, resource: "Master")
    } catch {
        // 同梱の Master.json はアプリの作りが正しければ必ず読める (単体テスト MasterTests が確かめている)。読めない時は作りの誤りなので止める
        fatalError("同梱のデータを読めない: \(error)")
    }
}()

#Preview {
    ReviewScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
