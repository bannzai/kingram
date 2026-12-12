import SwiftData
import SwiftUI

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
    /// アプリを開いた後に変わった依頼。変わるまでは nil で、受け取らない
    @State private var changedRequest: GutPostRequest?
    /// `changedRequest` を作った日の区間
    @State private var changedRequestDay: DateInterval?

    /// 見た目は無く、依頼が変わるたびに受け取りを始める。続けて変わった時は前の受け取りの待ちを取り消す (`.task(id:)` が前の task を取り消す)
    var body: some View {
        let today = dayInterval(date: .now, calendar: .current)
        Color.clear
            .onChange(
                of: gutPostRequest(
                    meals: meals, walks: walks, stools: stools, interval: today, master: master ?? recordScreenMaster,
                    tuning: tuningStore.tuning)
            ) { _, request in
                changedRequest = request
                changedRequestDay = today
            }
            .task(id: changedRequest) {
                guard let changedRequest, let changedRequestDay else { return }
                await timeline.prefetch(source: gutPostSource, request: changedRequest, requestDay: changedRequestDay, delay: gutPostPrefetchDelay, now: { .now })
            }
    }
}

/// 記録が変わってから先読みを始めるまで待つ長さ。2 秒: 写真から記録で選んだ食材をまとめて入れた時と、続けて記録を足した時の変化を 1 回の受け取りにまとめ、
/// 記録の後に腸内SNS のタブへ移るまで (タブを押すまで 1 秒前後) に受け取りを始めておける長さとして選んだ。実測はしていない
let gutPostPrefetchDelay: Duration = .seconds(2)
