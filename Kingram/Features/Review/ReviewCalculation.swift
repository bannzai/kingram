import Foundation

/// `lastDay` の日で終わる `count` 日の、各日の 0 時を古い順に返す。`count` が 0 以下の時は空。
func consecutiveDays(lastDay: Date, count: Int, calendar: Calendar) -> [Date] {
    guard count > 0 else {
        return []
    }
    return (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: lastDay)) }
}

/// 期間 `interval` に含まれる各日の 0 時を古い順に返す。ふりかえりの 7 日は `oneWeekInterval(now:calendar:)` の各日 (健康への作用の画面の「今週」と同じ期間。`documents/DIRECTION.md` の「決めたこと」)。
func daysInInterval(interval: DateInterval, calendar: Calendar) -> [Date] {
    // 各日の 0 時は日ごとに startOfDay で取り直す (0 時が無い日のある地域で、前の日に 1 日足すと 1 時のまま後の日に続き、consecutiveDays の日と一致しなくなるため)
    let firstDay = calendar.startOfDay(for: interval.start)
    return (0...).lazy
        .map { offset in calendar.date(byAdding: .day, value: offset, to: firstDay).map { calendar.startOfDay(for: $0) } }
        // 日を求められない時 (通常の calendar では起きない) は、そこで並べるのをやめる
        .prefix { $0.map { $0 < interval.end } ?? false }
        .compactMap { $0 }
}

/// `day` を含む 1 日 (その日の 0 時以上、翌日の 0 時未満) を返す。夏時間のある地域で 24 時間でない日も、calendar の 1 日の長さで返す。
func dayInterval(day: Date, calendar: Calendar) -> DateInterval {
    guard let interval = calendar.dateInterval(of: .day, for: day) else {
        // グレゴリオ暦などの通常の calendar では .day の期間は必ず求まり、ここには来ない。来た時は 0 時から 24 時間 (夏時間の無い日の 1 日の長さ) で代える
        return DateInterval(start: calendar.startOfDay(for: day), duration: 24 * 60 * 60)
    }
    return interval
}

/// `date` が期間 (`interval.start` 以上 `interval.end` 未満) に入るかを返す。`DateInterval.contains` は終わりの時刻も含むため、翌日の 0 時の記録が前の日にも入らないように終わりを含めない。
func isInDayInterval(date: Date, interval: DateInterval) -> Bool {
    interval.start <= date && date < interval.end
}

/// 期間に食べたものの食物繊維の量 (g) の合計を返す。同梱のデータに無い食材の記録は 0 g として数える。
func fiberGrams(meals: [MealRecord], interval: DateInterval, master: Master) -> Double {
    meals
        .filter { isInDayInterval(date: $0.eatenDateTime, interval: interval) }
        .reduce(0) { total, meal in
            guard let food = master.foods.first(where: { $0.id == meal.foodID }) else {
                return total
            }
            return total + fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: meal.grams)
        }
}

/// 期間に集めた菌の数 (匹) の、全ての菌の合計を返す。数え方は `collectedBacteria(meals:stools:interval:master:tuning:)` のとおり。
func collectedBacteriaTotal(meals: [MealRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning) -> Double {
    collectedBacteria(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning).values.reduce(0, +)
}

/// 期間に歩いた時間 (分) の合計を返す。
func walkMinutes(walks: [WalkRecord], interval: DateInterval) -> Int {
    walks.filter { isInDayInterval(date: $0.walkedDateTime, interval: interval) }.reduce(0) { $0 + $1.minutes }
}

/// 期間のお通じを時刻の順に返す。
func stoolsInInterval(stools: [StoolRecord], interval: DateInterval) -> [StoolRecord] {
    stools.filter { isInDayInterval(date: $0.passedDateTime, interval: interval) }.sorted { $0.passedDateTime < $1.passedDateTime }
}

/// `day` の日 (`calendar` のタイムゾーンでの年月日) の実感を返す。無い時は nil。同じ日に複数ある時 (記録の画面が 1 日 1 件にするため、通常は起きない) は、並びの最後のものを返す。
/// 実感の日は `feltDate(dateTime:timeZone:)` で求めた値と比べる (`feltDate` は年月日の UTC の 0 時で、端末の暦の「同じ日か」で比べると UTC より西の地域で前の日にずれるため)。
func feelingOfDay(feelings: [FeelingRecord], day: Date, calendar: Calendar) -> FeelingRecord? {
    feelings.last { $0.feltDate == feltDate(dateTime: day, timeZone: calendar.timeZone) }
}

/// お通じのあった日 `stoolDay` までの `lookbackDays` 日間 (お通じの日を含む) の、食物繊維の量 (g) の 1 日あたりの平均を返す。`lookbackDays` が 0 以下の時は 0。
func lookbackAverageFiberGrams(meals: [MealRecord], stoolDay: Date, lookbackDays: Int, master: Master, calendar: Calendar) -> Double {
    let days = consecutiveDays(lastDay: stoolDay, count: lookbackDays, calendar: calendar)
    guard !days.isEmpty else {
        return 0
    }
    return days.reduce(0) { $0 + fiberGrams(meals: meals, interval: dayInterval(day: $1, calendar: calendar), master: master) } / Double(days.count)
}

/// お通じのあった日 `stoolDay` までの `lookbackDays` 日間 (お通じの日を含む) に集めた菌の数 (匹) を返す。
/// 日ごとの列に出す数 (`collectedBacteriaTotal` の 1 日分を整数に四捨五入した数) の合計で、まとめの数が並べた列の数の和と一致する (小数のまま足してから丸めると、列の和と 1 匹ずれることがあるため)。
func lookbackCollectedBacteriaTotal(meals: [MealRecord], stools: [StoolRecord], stoolDay: Date, lookbackDays: Int, master: Master, tuning: Tuning, calendar: Calendar) -> Int {
    consecutiveDays(lastDay: stoolDay, count: lookbackDays, calendar: calendar).reduce(0) {
        $0 + Int(collectedBacteriaTotal(meals: meals, stools: stools, interval: dayInterval(day: $1, calendar: calendar), master: master, tuning: tuning).rounded())
    }
}

/// `days` のうちお通じのあった日の添字を、新しい順 (添字の大きい順) に返す。まとめはこの順に並べる。
func stoolDayIndicesNewestFirst(days: [Date], stools: [StoolRecord], calendar: Calendar) -> [Int] {
    days.indices.filter { !stoolsInInterval(stools: stools, interval: dayInterval(day: days[$0], calendar: calendar)).isEmpty }.sorted(by: >)
}

/// 表で背景を敷く日 (`days` の中の最後のお通じの日までの `lookbackDays` 日、お通じの日を含む) を古い順に返す。`days` にお通じが無い時は空。
func lookbackHighlightedDays(days: [Date], stools: [StoolRecord], lookbackDays: Int, calendar: Calendar) -> [Date] {
    guard let latestStoolDayIndex = stoolDayIndicesNewestFirst(days: days, stools: stools, calendar: calendar).first else {
        return []
    }
    return consecutiveDays(lastDay: days[latestStoolDayIndex], count: lookbackDays, calendar: calendar)
}

/// `days` の中で 1 日のお通じの回数が最も多い日の回数を返す。表のお通じの行の高さに使う。`days` が空の時は 0。
func maxStoolCountOfDay(days: [Date], stools: [StoolRecord], calendar: Calendar) -> Int {
    // 日が無い時は回数の最大も無く、お通じの無い週と同じ 0 回として扱う
    days.map { stoolsInInterval(stools: stools, interval: dayInterval(day: $0, calendar: calendar)).count }.max() ?? 0
}
