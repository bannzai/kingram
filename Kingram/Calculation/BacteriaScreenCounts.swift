import Foundation

/// 菌の画面で見る期間。
enum BacteriaPeriod: String, CaseIterable, Identifiable {
    /// 今日 (今日の 0 時から明日の 0 時まで)
    case today
    /// 1 週間 (6 日前の 0 時から明日の 0 時まで。今日を含む直近 7 日)
    case week

    /// 期間の切り替えの選択肢を並べる時に、期間ごとに見分けるための値
    var id: String { rawValue }

    /// 期間の切り替えに出す名前
    var title: String {
        switch self {
        case .today: "今日"
        case .week: "1 週間"
        }
    }

    /// `now` の日を最後の日とする期間を返す。日の区切りは `calendar` で決める。
    func interval(now: Date, calendar: Calendar) -> DateInterval {
        let startOfToday = calendar.startOfDay(for: now)
        // 1: 期間の終わりを今日の終わり (明日の 0 時) にする
        guard let end = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            preconditionFailure("暦の上で今日の翌日を求められない: \(now)")
        }
        switch self {
        case .today:
            return DateInterval(start: startOfToday, end: end)
        case .week:
            // -6: 今日を含めて 7 日にする
            guard let start = calendar.date(byAdding: .day, value: -6, to: startOfToday) else {
                preconditionFailure("暦の上で 6 日前を求められない: \(now)")
            }
            return DateInterval(start: start, end: end)
        }
    }
}

/// `interval` の中 (始まりを含み、終わりを含まない) に食べたものの記録が 1 件でもあるかを返す。菌の画面で記録を促す 1 行を出すかを決める。
func hasMeal(meals: [MealRecord], interval: DateInterval) -> Bool {
    meals.contains { interval.start <= $0.eatenDateTime && $0.eatenDateTime < interval.end }
}

/// `interval` の中 (始まりを含み、終わりを含まない) にお通じの記録が 1 件でもあるかを返す。菌の画面の「旅立った」の行を出すかを決める。
func hasStool(stools: [StoolRecord], interval: DateInterval) -> Bool {
    stools.contains { interval.start <= $0.passedDateTime && $0.passedDateTime < interval.end }
}

/// 集めた菌の数 (匹) を、菌の画面の一覧に出す行にして返す。
///
/// 行は同梱のデータの菌の順に並べ、数は四捨五入した整数にする。整数で 0 匹になる菌と、同梱のデータに無い菌は出さない。
func bacteriumCountRows(collected: [Bacterium.ID: Double], master: Master) -> [(bacterium: Bacterium, count: Int)] {
    master.bacteria.compactMap { bacterium in
        let count = Int((collected[bacterium.id] ?? 0).rounded())
        return count > 0 ? (bacterium, count) : nil
    }
}

/// 期間のお通じで旅立った菌の数 (匹) を返す。
///
/// お通じが無いとした時の一覧の数の和 (`bacteriumCountRows` の菌ごとに四捨五入した数の和) から、お通じを数えた時の一覧の数の和を引いた差。
/// 菌の画面の上の合計も一覧の数の和のため、お通じの前後の合計の差と旅立った数が一致する。
func departedBacteriaCount(meals: [MealRecord], stools: [StoolRecord], interval: DateInterval, master: Master, tuning: Tuning) -> Int {
    bacteriumCountRows(collected: collectedBacteria(meals: meals, stools: [], interval: interval, master: master, tuning: tuning), master: master).map(\.count).reduce(0, +)
        - bacteriumCountRows(collected: collectedBacteria(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning), master: master).map(\.count).reduce(0, +)
}

/// 腸の中に描く菌を、1 匹ずつ並べて返す。
///
/// 数の合計が `limit` を超える時は、菌ごとの数を同じ割合で減らし (端数は切り捨て)、合計を `limit` 以下にする。
/// 並びは行の順で、同じ菌が続く。
func drawnBacteria(rows: [(bacterium: Bacterium, count: Int)], limit: Int) -> [Bacterium] {
    let total = rows.map(\.count).reduce(0, +)
    let ratio = total > limit ? Double(max(limit, 0)) / Double(total) : 1
    return rows.flatMap { row in
        Array(repeating: row.bacterium, count: Int((Double(row.count) * ratio).rounded(.down)))
    }
}
