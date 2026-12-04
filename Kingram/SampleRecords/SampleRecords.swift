#if DEBUG
    import Foundation
    import SwiftData

    /// 見本の記録 (食べたものとお通じ) を `context` に入れて保存する。DEBUG ビルドだけにある。
    ///
    /// 記録は `now` の日を最後の日とする直近 7 日に置き、日時は各日の 0 時からの時間で決める (テストを動かす時刻によらず今日の記録が今日に入るため)。
    /// 今日の分は、朝食べたものの後にお通じがあり、昼にまた食べた形にする (菌の画面の「旅立った」の行が出る形)。
    /// 記録の ID は決まった値で、同じ ID の記録が既にあれば足さずに日時だけを今回の `now` から求めた値に書き換える。
    /// 何回呼んでも見本の記録は 1 組で、前の日に入れた見本の記録も今日を最後の日とする 7 日に置き直される。
    @MainActor func insertSampleRecords(context: ModelContext, now: Date, calendar: Calendar) throws {
        let startOfToday = calendar.startOfDay(for: now)
        /// `daysAgo` 日前の 0 時から `hours` 時間後の日時を返す。
        func dateTime(daysAgo: Int, hours: Double) -> Date {
            guard let startOfDay = calendar.date(byAdding: .day, value: -daysAgo, to: startOfToday) else {
                preconditionFailure("暦の上で \(daysAgo) 日前を求められない: \(now)")
            }
            return startOfDay.addingTimeInterval(hours * 60 * 60)
        }
        /// 見本の記録の ID。`number` ごとに決まった UUID を返す。
        func sampleID(number: Int) -> UUID {
            guard let id = UUID(uuidString: String(format: "5A3B1E00-0000-4000-8000-%012d", number)) else {
                preconditionFailure("見本の記録の ID を作れない: \(number)")
            }
            return id
        }
        // 食材と量は見本の記録の画面 (ごぼう 100 g・冷やごはん 150 g・納豆 45 g) と、1 週間で同梱のデータの菌の多くに線が届く組み合わせから選んだ
        let existingMeals = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<MealRecord>()).map { ($0.id, $0) })
        for meal in [
            MealRecord(id: sampleID(number: 1), eatenDateTime: dateTime(daysAgo: 0, hours: 7), foodID: "food:mext-8-2023:06084", grams: 100),
            MealRecord(id: sampleID(number: 2), eatenDateTime: dateTime(daysAgo: 0, hours: 7), foodID: "food:mext-8-2023:04046", grams: 45),
            MealRecord(id: sampleID(number: 3), eatenDateTime: dateTime(daysAgo: 0, hours: 12), foodID: "food:mext-8-2023:01088", grams: 150),
            MealRecord(id: sampleID(number: 4), eatenDateTime: dateTime(daysAgo: 1, hours: 8), foodID: "food:mext-8-2023:01004", grams: 50),
            MealRecord(id: sampleID(number: 5), eatenDateTime: dateTime(daysAgo: 1, hours: 8), foodID: "food:mext-8-2023:13025", grams: 100),
            MealRecord(id: sampleID(number: 6), eatenDateTime: dateTime(daysAgo: 3, hours: 19), foodID: "food:mext-8-2023:06263", grams: 80),
            MealRecord(id: sampleID(number: 7), eatenDateTime: dateTime(daysAgo: 3, hours: 19), foodID: "food:mext-8-2023:09041", grams: 20),
            MealRecord(id: sampleID(number: 8), eatenDateTime: dateTime(daysAgo: 4, hours: 15), foodID: "food:mext-8-2023:07148", grams: 150),
            MealRecord(id: sampleID(number: 9), eatenDateTime: dateTime(daysAgo: 5, hours: 12), foodID: "food:mext-8-2023:02007", grams: 100),
        ] {
            if let existingMeal = existingMeals[meal.id] {
                existingMeal.eatenDateTime = meal.eatenDateTime
            } else {
                context.insert(meal)
            }
        }
        let existingStools = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<StoolRecord>()).map { ($0.id, $0) })
        for stool in [
            StoolRecord(id: sampleID(number: 101), passedDateTime: dateTime(daysAgo: 0, hours: 8), form: .banana),
            StoolRecord(id: sampleID(number: 102), passedDateTime: dateTime(daysAgo: 4, hours: 8), form: .soft),
        ] {
            if let existingStool = existingStools[stool.id] {
                existingStool.passedDateTime = stool.passedDateTime
            } else {
                context.insert(stool)
            }
        }
        try context.save()
    }
#endif
