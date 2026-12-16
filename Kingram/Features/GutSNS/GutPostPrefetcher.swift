import SwiftData
import SwiftUI
import UIKit

/// その日の記録を足して AI の投稿の依頼 (`gutPostRequest`) が変わった時に、腸内SNS の画面を開く前に `timeline` へ投稿を受け取っておく、見た目の無い画面。
/// アプリの入口の画面 (`ContentView`) の裏に置く。アプリを開いた時の依頼では受け取らない (記録をしていない日に腸内SNS を開かない人の分まで AI を呼ばないため)。
/// 依頼が変わらない記録 (実感・前の日の記録) と、量の直し・記録の削除では受け取らない。
struct GutPostPrefetcher: View {
    /// 投稿を受け取っておくタイムライン
    var timeline: GutSNSTimeline
    /// アプリが前に出たかを見るため
    @Environment(\.scenePhase) private var scenePhase
    /// 依頼を作る日の区間。アプリが前に出た時と、開いたまま 0 時を過ぎた時に求め直す (記録の画面と同じ)。
    /// 求め直すと比べる基準が新しい日に移るため、前の日から開いたままでも、その日の最初の記録から先読みする
    @State private var today = dayInterval(date: .now, calendar: .current)

    /// 見た目は無く、`today` の日の記録を読んで先読みする画面を置き、日を求め直すきっかけを見る
    var body: some View {
        // id: 日を求め直した時に、その日の記録を読む画面を作り直し、比べる基準を新しい日に移すため。
        // 作り直した画面は最初の依頼を基準にし、作り直しだけでは先読みしない
        GutPostDayPrefetcher(timeline: timeline, day: today)
            .id(today)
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
    }
}

/// `day` の日の記録だけを読み、その日の依頼が記録を足して変わった時に先読みする、見た目の無い画面。
/// 常に置かれるため、全部の日の記録ではなく `day` の記録だけを読む (依頼はその日の記録だけで決まる。`gutPostRequest(meals:walks:stools:interval:master:tuning:)`)
private struct GutPostDayPrefetcher: View {
    /// 投稿を受け取っておくタイムライン
    var timeline: GutSNSTimeline
    /// 依頼を作る日の区間
    let day: DateInterval
    /// 自分の腸の投稿を受け取るもの
    @Environment(\.gutPostSource) private var gutPostSource
    /// 依頼に入れる食材の名前を引く同梱のデータ
    @Environment(\.master) private var master
    /// 旅立った菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// `day` の食べたもの
    @Query private var meals: [MealRecord]
    /// `day` の歩いた記録
    @Query private var walks: [WalkRecord]
    /// `day` のお通じ
    @Query private var stools: [StoolRecord]
    /// アプリを開いた後に記録を足して変わった依頼を、依頼を作った日の区間をキーにして持つ。足した記録が無い時は nil で、受け取らない (待っていた先読みも取り消す)。
    /// 日もキーに含めるのは、先読みに依頼の日を渡すため
    @State private var changedDayRequest: [DateInterval: GutPostRequest]?
    /// `changedDayRequest` を、足した記録があるかを見るために比べた相手の依頼。先読みしない時 (`changedDayRequest` が nil) は nil。
    /// 先読みの待ちの間の変化は、直前の依頼ではなくこの依頼と比べる (記録を足してすぐ量を入れた時に、足した分の先読みを残すため)
    @State private var comparedDayRequest: [DateInterval: GutPostRequest]?
    /// `changedDayRequest` を決めた時の `timeline.latestLoadNumber`。先読みがまだ待っているかを、その後に受け取りが始まったかで見分けるために使う
    @State private var changedLoadNumber = 0

    /// `day` の記録を読む画面を作る。@Query の条件を日ごとに変えるため init で作る (記録の画面の `RecordDayList` と同じ)
    init(timeline: GutSNSTimeline, day: DateInterval) {
        self.timeline = timeline
        self.day = day
        _meals = Query(dayMealsDescriptor(interval: day))
        _walks = Query(dayWalksDescriptor(interval: day))
        _stools = Query(dayStoolsDescriptor(interval: day))
    }

    /// 見た目は無く、記録を足して依頼が変わるたびに受け取りを始める。続けて変わった時は前の受け取りの待ちを取り消す (`.task(id:)` が前の task を取り消す)
    var body: some View {
        Color.clear
            .onChange(
                of: [day: gutSNSPostRequest(meals: meals, walks: walks, stools: stools, day: day, master: master, tuning: tuningStore.tuning)]
            ) { old, new in
                let compared = comparedGutPostRequest(
                    old: old, waitingCompared: comparedDayRequest,
                    // false: 先読みを始めていない時。この時は waitingCompared も nil で、どちらの値でも old と比べる
                    hasStartedLoading: changedDayRequest?.values.first.map { timeline.hasStartedLoading(request: $0, after: changedLoadNumber) } ?? false)
                changedDayRequest = addedRecordGutPostRequest(compared: compared, new: new)
                comparedDayRequest = changedDayRequest == nil ? nil : compared
                changedLoadNumber = timeline.latestLoadNumber
            }
            .task(id: changedDayRequest) {
                guard let dayRequest = changedDayRequest?.first else { return }
                await timeline.prefetch(source: gutPostSource, request: dayRequest.value, requestDay: dayRequest.key, delay: gutPostPrefetchDelay, now: { .now })
            }
    }
}

/// 先読みの画面が見ている「日の区間をキーにしたその日の依頼」が `compared` から `new` に変わり、その日の記録が足されている時に、先読みする日の区間と依頼 (`new`) を返す。
/// 2 つの日が違う時は nil を返す (違う日の依頼どうしは、記録が変わっていなくても違って見えるため)。
/// 先読みの画面 (`GutPostDayPrefetcher`) は日ごとに作り直すため、今の呼び出し元では 2 つの日は同じになる。
/// 量の直しと記録の削除だけの時も nil を返す (食べたものは量を入れずに記録して後から量を入れる。直すたびに先読みすると、その日に腸内SNS を開かない人の分まで AI を呼ぶため)
func addedRecordGutPostRequest(compared: [DateInterval: GutPostRequest], new: [DateInterval: GutPostRequest]) -> [DateInterval: GutPostRequest]? {
    guard compared.keys == new.keys, let comparedRequest = compared.values.first, let newRequest = new.values.first else { return nil }
    return hasAddedRecord(compared: comparedRequest, new: newRequest) ? new : nil
}

/// `new` に、`compared` に無い記録があるかを返す。食べたものは件数、歩いた記録は分数の合計、お通じは旅立った菌の数が増えたことで見る。
/// お通じの後に食べたものの量を直した時も旅立った菌の数は変わるため、2 つ目以降のお通じは、食べたものが同じ時だけ足されたとみなす
private func hasAddedRecord(compared: GutPostRequest, new: GutPostRequest) -> Bool {
    if new.meals.count > compared.meals.count || new.walkMinutes > compared.walkMinutes { return true }
    guard let newStool = new.stool else { return false }
    guard let comparedStool = compared.stool else { return true }
    return new.meals == compared.meals && newStool.departedCount > comparedStool.departedCount
}

/// 足した記録があるかを見るために、変わった後の依頼と比べる相手を返す。
/// `old` は変わる直前の依頼、`waitingCompared` は最後に始めた先読みが比べた相手 (先読みを始めていない時は nil)、`hasStartedLoading` はその先読みの依頼をもう受け取り始めたか。
/// 先読みがまだ待っている時は `waitingCompared`、それ以外は `old` を返す
func comparedGutPostRequest(
    old: [DateInterval: GutPostRequest], waitingCompared: [DateInterval: GutPostRequest]?, hasStartedLoading: Bool
) -> [DateInterval: GutPostRequest] {
    guard let waitingCompared, !hasStartedLoading else { return old }
    return waitingCompared
}

/// 記録が変わってから先読みを始めるまで待つ長さ。2 秒: 写真から記録で選んだ食材をまとめて入れた時と、続けて記録を足した時の変化を 1 回の受け取りにまとめる長さとして選んだ。実測はしていない。
/// 待つ間に腸内SNS を開いた時は、開いた時の受け取りが先に始まり、先読みは受け取らずに終わる (待ちはこの先読みが無い時と同じ)
let gutPostPrefetchDelay: Duration = .seconds(2)
