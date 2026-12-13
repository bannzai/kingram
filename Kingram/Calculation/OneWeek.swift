import Foundation
import SwiftUI

/// `now` を含む日と、その前の 6 日の 7 日間を返す。`start` は 6 日前の 0 時、`end` は翌日の 0 時 (この時刻を含まない)。
/// 画面の「今週」「1 週間」の期間で、日の区切りは `calendar` のタイムゾーンで決める。
/// 月曜始まりのような暦の週ではなく、今日を末尾にした 7 日間にする (見本のふりかえりが、今日の木曜を末尾に金曜から並べているため)。
func oneWeekInterval(now: Date, calendar: Calendar) -> DateInterval {
    let startOfToday = calendar.startOfDay(for: now)
    // -6: 今日を含めて 7 日にするため。日付の足し引きは夏時間で 1 日が 24 時間でない日があるため、秒ではなく暦の日で行う
    return DateInterval(
        start: calendar.date(byAdding: .day, value: -6, to: startOfToday)!,
        end: calendar.date(byAdding: .day, value: 1, to: startOfToday)!
    )
}

/// 「今週」を出す画面 (健康への作用・つながり) の「今週」の末尾の日を決める時刻を、アプリの前後の状態が `scenePhase` に変わった時にどう更新するかを返す。
/// アプリが前に戻った時 (`.active`) は今の時刻 `now` を返し (後ろにいた間に日をまたいでも今日の週に合わせるため)、それ以外 (`.inactive`・`.background`) は今の値 `current` のまま返す。
nonisolated func weekReferenceDateAfterScenePhaseChange(current: Date, scenePhase: ScenePhase, now: Date) -> Date {
    scenePhase == .active ? now : current
}
