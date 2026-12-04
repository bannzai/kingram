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
                today: .now,
                calendar: .current
            )
        }
        .background(Palette.background)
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
