import SwiftData
import SwiftUI
import UIKit

/// その日の記録から作る AI の投稿の依頼 (`gutPostRequest`) が変わった時に、腸内SNS の画面を開く前に `timeline` へ投稿を受け取っておく、見た目の無い画面。
/// アプリの入口の画面 (`ContentView`) の裏に置く。アプリを開いた時の依頼では受け取らない (記録をしていない日に腸内SNS を開かない人の分まで AI を呼ばないため)。
/// 依頼が変わらない記録 (実感・前の日の記録) では受け取らない。
struct GutPostPrefetcher: View {
    /// 投稿を受け取っておくタイムライン
    var timeline: GutSNSTimeline
    /// 自分の腸の投稿を受け取るもの
    @Environment(\.gutPostSource) private var gutPostSource
    /// 依頼に入れる食材の名前を引く同梱のデータ
    @Environment(\.master) private var master
    /// 旅立った菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 全部の食べたもの (旅立った菌の数を求めるため全部の日を読む。腸内SNS の画面と同じ)
    @Query private var meals: [MealRecord]
    /// 全部の歩いた記録
    @Query private var walks: [WalkRecord]
    /// 全部のお通じ
    @Query private var stools: [StoolRecord]
    /// アプリが前に出たかを見るため
    @Environment(\.scenePhase) private var scenePhase
    /// 依頼を作る日の区間。アプリが前に出た時と、開いたまま 0 時を過ぎた時に求め直す (記録の画面と同じ)。
    /// 求め直すと比べる基準が新しい日に移るため、前の日から開いたままでも、その日の最初の記録から先読みする
    @State private var today = dayInterval(date: .now, calendar: .current)
    /// アプリを開いた後に変わった依頼を、依頼を作った日の区間をキーにして持つ。変わるまでは nil で、受け取らない。
    /// 日もキーに含めるのは、前の日と同じ内容の依頼を今日作った時も、受け取りを始め直すため (`.task(id:)` が値の変化で始め直す)
    @State private var changedDayRequest: [DateInterval: GutPostRequest]?

    /// 見た目は無く、依頼が変わるたびに受け取りを始める。続けて変わった時は前の受け取りの待ちを取り消す (`.task(id:)` が前の task を取り消す)
    var body: some View {
        Color.clear
            .onChange(
                of: [today: gutSNSPostRequest(meals: meals, walks: walks, stools: stools, day: today, master: master, tuning: tuningStore.tuning)]
            ) { old, new in
                changedDayRequest = sameDayChangedGutPostRequest(old: old, new: new) ?? changedDayRequest
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    today = dayInterval(date: .now, calendar: .current)
                }
            }
            // 開いたまま 0 時を過ぎた時に届く通知
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                today = dayInterval(date: .now, calendar: .current)
            }
            #if DEVELOPER_MENU
                // 開発者メニューの「先読みの日を 1 週間前のままにする」: 開いたまま日をまたいだ状態を作り、日付が変わった時と前に戻った時に先読みの日を求め直すことを UI テストから確かめるため。
                // 1 週間前 (7 日前) にするのは、見本の記録 (今日から 6 日前まで) を入れてもその日の依頼が変わらず、求め直さない時は先読みしないことで見分けられるため
                .onReceive(NotificationCenter.default.publisher(for: .developerMenuKeepGutPostPrefetcherOnPreviousWeek)) { _ in
                    if let previousWeek = Calendar.current.date(byAdding: .day, value: -7, to: .now) {
                        today = dayInterval(date: previousWeek, calendar: .current)
                    }
                }
            #endif
            .task(id: changedDayRequest) {
                guard let dayRequest = changedDayRequest?.first else { return }
                await timeline.prefetch(source: gutPostSource, request: dayRequest.value, requestDay: dayRequest.key, delay: gutPostPrefetchDelay, now: { .now })
            }
    }
}

/// 先読みの画面が見ている「日の区間をキーにしたその日の依頼」が `old` から `new` に変わった時に、先読みする日の区間と依頼 (`new`) を返す。
/// 2 つの日が違う時 (日付が変わった時の評価) は nil を返し、比較の基準を新しい日に移すだけにする。
/// 日付が変わると、今日の記録が変わっていなくても今日の依頼は前の日の依頼と違って見えるため
func sameDayChangedGutPostRequest(old: [DateInterval: GutPostRequest], new: [DateInterval: GutPostRequest]) -> [DateInterval: GutPostRequest]? {
    old.keys == new.keys ? new : nil
}

/// 記録が変わってから先読みを始めるまで待つ長さ。2 秒: 写真から記録で選んだ食材をまとめて入れた時と、続けて記録を足した時の変化を 1 回の受け取りにまとめる長さとして選んだ。実測はしていない。
/// 待つ間に腸内SNS を開いた時は、開いた時の受け取りが先に始まり、先読みはそれに合流する (待ちはこの先読みが無い時と同じ)
let gutPostPrefetchDelay: Duration = .seconds(2)
