import Foundation
import SwiftUI
import Testing

@testable import Kingram

/// 健康への作用の画面の「今週」の期間と、同梱のデータの領域のテスト。
struct HealthEffectCountTests {
    /// 日本の時刻で日を区切る暦
    let tokyoCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    /// `calendar` の時刻で `year` 年 `month` 月 `day` 日 `hour` 時の日時を作る。
    func makeDate(calendar: Calendar, year: Int, month: Int, day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// 今週は、今日を末尾にした 7 日間 (6 日前の 0 時から翌日の 0 時の手前まで)。
    @Test func oneWeekEndsWithToday() {
        let interval = oneWeekInterval(now: makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 3, hour: 10), calendar: tokyoCalendar)
        #expect(interval.start == makeDate(calendar: tokyoCalendar, year: 2026, month: 11, day: 27))
        #expect(interval.end == makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 4))
    }

    /// 今日の 0 時ちょうどでも、今日を含む 7 日間になる (前の日を末尾にしない)。
    @Test func oneWeekAtMidnightStillIncludesToday() {
        let interval = oneWeekInterval(now: makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 3), calendar: tokyoCalendar)
        #expect(interval.start == makeDate(calendar: tokyoCalendar, year: 2026, month: 11, day: 27))
        #expect(interval.end == makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 4))
    }

    /// 夏時間に切り替わる週も、暦の日で 7 日を数える (秒で 7 × 24 時間を引くと 1 時間ずれる)。
    @Test func oneWeekCountsCalendarDaysAcrossDaylightSavingTime() {
        var newYorkCalendar = Calendar(identifier: .gregorian)
        newYorkCalendar.timeZone = TimeZone(identifier: "America/New_York")!
        // 2026-03-08 に夏時間が始まる
        let interval = oneWeekInterval(now: makeDate(calendar: newYorkCalendar, year: 2026, month: 3, day: 10, hour: 12), calendar: newYorkCalendar)
        #expect(interval.start == makeDate(calendar: newYorkCalendar, year: 2026, month: 3, day: 4))
        #expect(interval.end == makeDate(calendar: newYorkCalendar, year: 2026, month: 3, day: 11))
        #expect(interval.duration == 7 * 24 * 60 * 60 - 60 * 60)
    }

    /// 同梱のデータの 10 領域の全てに、内訳として開く菌が 1 つ以上ある (押しても何も出ない領域が無い)。
    @Test func bundledEffectsAllHaveBacteria() throws {
        let master = try loadBundledJSON(type: Master.self, resource: "Master")
        #expect(master.effects.count == 10)
        for effect in master.effects {
            #expect(!effectBacteriumCounts(effect: effect, collected: [:], master: master).isEmpty, "\(effect.name) に関わる菌が無い")
        }
    }

    /// アプリが前に戻った時は、今週の末尾の日を決める時刻を今の時刻に更新する (後ろにいた間に日をまたいでも今日の週になる)。
    @Test func weekReferenceDateMovesToNowWhenAppBecomesActive() {
        let now = makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 4, hour: 8)
        #expect(
            weekReferenceDateAfterScenePhaseChange(
                current: makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 3, hour: 23), scenePhase: .active, now: now
            ) == now)
    }

    /// アプリが前から外れる時 (`.inactive`・`.background`) は、時刻を変えない。
    @Test func weekReferenceDateStaysWhenAppLeavesForeground() {
        let current = makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 3, hour: 23)
        let now = makeDate(calendar: tokyoCalendar, year: 2026, month: 12, day: 4, hour: 8)
        #expect(weekReferenceDateAfterScenePhaseChange(current: current, scenePhase: .inactive, now: now) == current)
        #expect(weekReferenceDateAfterScenePhaseChange(current: current, scenePhase: .background, now: now) == current)
    }
}
