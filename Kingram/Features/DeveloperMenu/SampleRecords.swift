#if DEBUG
    import Foundation
    import SwiftData

    /// 見本の記録の ID。何番目の見本かから毎回同じ UUID を作る (入れ直した時に前の見本を見分けて置き換えるため)。
    /// 先頭の 7 バイトは "KINGRAM" の ASCII で、利用者が入れた記録の UUID (乱数) とぶつからない。
    func sampleRecordID(sampleIndex: Int) -> UUID {
        UUID(uuid: (0x4B, 0x49, 0x4E, 0x47, 0x52, 0x41, 0x4D, 0, 0, 0, 0, 0, 0, 0, UInt8((sampleIndex >> 8) & 0xFF), UInt8(sampleIndex & 0xFF)))
    }

    /// 今日から 6 日前までの 7 日分の見本の記録 (食べたもの・歩いた・お通じ・実感) を作る。
    /// 同じ `now` なら同じ ID・同じ値の記録を返す。食材は同梱の Master.json の食材 (成分表の食品番号) から選んだ。
    /// 見本は DEBUG ビルドだけで使うため、App Store 配布のビルドに入る同梱のファイルではなくコードに置く。
    func makeSampleRecords(now: Date, calendar: Calendar = .current) -> (meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], feelings: [FeelingRecord]) {
        /// 日ごとの歩いた時間 (分)。0 の日は歩いた記録を入れない (歩かない日もある 1 週間にするため)
        let walkMinutes = [30, 20, 45, 0, 25, 40, 15]
        /// 日ごとのお通じ。nil の日はお通じが無い (旅立ちが無い日もある 1 週間にするため)
        let stools: [(hour: Int, minute: Int, form: StoolForm)?] = [(7, 40, .banana), nil, (8, 10, .hard), (7, 20, .banana), nil, (9, 0, .soft), (7, 30, .banana)]
        /// 日ごとの実感 (おなかの軽さ・肌の調子・気分)
        let feelings: [(bellyLightness: Int, skinCondition: Int, mood: Int)] = [(4, 3, 4), (2, 3, 3), (3, 3, 4), (4, 4, 5), (2, 2, 3), (3, 4, 4), (5, 4, 4)]

        var records: (meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], feelings: [FeelingRecord]) = ([], [], [], [])
        // 1 日分の献立。並びは時・分・食材の ID・量 (g)。量は 1 食で食べる量の目安
        for (daysAgo, menu)
            in ([
                [(7, 30, "food:mext-8-2023:01004", 30), (7, 30, "food:mext-8-2023:13025", 100), (12, 30, "food:mext-8-2023:06263", 60), (19, 0, "food:mext-8-2023:06084", 50)],
                [(8, 0, "food:mext-8-2023:04046", 45), (8, 0, "food:mext-8-2023:01170", 150), (19, 30, "food:mext-8-2023:10134", 80)],
                [(7, 45, "food:mext-8-2023:07107", 100), (12, 0, "food:mext-8-2023:06236", 40), (18, 45, "food:mext-8-2023:02007", 100)],
                [(8, 15, "food:mext-8-2023:13025", 100), (13, 0, "food:mext-8-2023:01088", 150), (19, 15, "food:mext-8-2023:17045", 18)],
                [(7, 30, "food:mext-8-2023:01004", 30), (12, 15, "food:mext-8-2023:08039", 40), (19, 0, "food:mext-8-2023:06136", 10)],
                [(8, 0, "food:mext-8-2023:04046", 45), (12, 30, "food:mext-8-2023:09041", 20), (19, 45, "food:mext-8-2023:06061", 80)],
                [(7, 50, "food:mext-8-2023:07148", 150), (12, 0, "food:mext-8-2023:04051", 40), (18, 30, "food:mext-8-2023:12004", 50)],
            ] as [[(hour: Int, minute: Int, foodID: Food.ID, grams: Double)]]).enumerated()
        {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)) else {
                continue
            }
            /// その日の `hour` 時 `minute` 分
            func dateTime(hour: Int, minute: Int) -> Date {
                // 時刻を合わせられない日 (夏時間の切り替わりで、その時刻が無い日) は、その日の 0 時に置く。見本の記録はその日のどこかにあれば足りるため
                calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            }
            // ID の番号は、記録の種類ごとに 100 ずつ・日ごとに 10 ずつ空ける (1 日の献立は 10 件より少ない)
            for (index, meal) in menu.enumerated() {
                records.meals.append(MealRecord(id: sampleRecordID(sampleIndex: daysAgo * 10 + index), eatenDateTime: dateTime(hour: meal.hour, minute: meal.minute), foodID: meal.foodID, grams: meal.grams))
            }
            if walkMinutes[daysAgo] > 0 {
                records.walks.append(WalkRecord(id: sampleRecordID(sampleIndex: 100 + daysAgo * 10), walkedDateTime: dateTime(hour: 17, minute: 30), minutes: walkMinutes[daysAgo]))
            }
            if let stool = stools[daysAgo] {
                records.stools.append(StoolRecord(id: sampleRecordID(sampleIndex: 200 + daysAgo * 10), passedDateTime: dateTime(hour: stool.hour, minute: stool.minute), form: stool.form))
            }
            records.feelings.append(
                FeelingRecord(id: sampleRecordID(sampleIndex: 300 + daysAgo * 10), feltDate: feltDate(dateTime: day, timeZone: calendar.timeZone), bellyLightness: feelings[daysAgo].bellyLightness, skinCondition: feelings[daysAgo].skinCondition, mood: feelings[daysAgo].mood)
            )
        }
        return records
    }

    /// 見本の記録を入れる。前に入れた見本の記録 (見本の ID の記録) を消してから入れ直すため、何回入れても見本は 1 組になる。
    /// 利用者が入れた記録は消さない。実感は 1 日 1 件のため、利用者が実感を付けた日には見本の実感を入れない。
    /// 利用者が見本の実感を付け直して値が見本と変わった記録は、利用者の実感として新しい ID にして残す。
    func replaceSampleRecords(modelContext: ModelContext, now: Date, calendar: Calendar = .current) throws {
        let samples = makeSampleRecords(now: now, calendar: calendar)
        let sampleIDs = Set(samples.meals.map(\.id) + samples.walks.map(\.id) + samples.stools.map(\.id) + samples.feelings.map(\.id))
        for meal in try modelContext.fetch(FetchDescriptor<MealRecord>()) where sampleIDs.contains(meal.id) {
            modelContext.delete(meal)
        }
        for walk in try modelContext.fetch(FetchDescriptor<WalkRecord>()) where sampleIDs.contains(walk.id) {
            modelContext.delete(walk)
        }
        for stool in try modelContext.fetch(FetchDescriptor<StoolRecord>()) where sampleIDs.contains(stool.id) {
            modelContext.delete(stool)
        }
        let sampleFeelingsByID = Dictionary(uniqueKeysWithValues: samples.feelings.map { ($0.id, $0) })
        var userFeltDates: Set<Date> = []
        for feeling in try modelContext.fetch(FetchDescriptor<FeelingRecord>()) {
            if let sample = sampleFeelingsByID[feeling.id] {
                // 実感の 3 つの値は見本の番号ごとに決まっていて日によらないため、値が見本のままなら入れた時のままの見本として消す
                if (feeling.bellyLightness, feeling.skinCondition, feeling.mood) == (sample.bellyLightness, sample.skinCondition, sample.mood) {
                    modelContext.delete(feeling)
                    continue
                }
                // 利用者が見本の日に実感を付け直すと、saveFeeling はその日の見本の記録の値を書き換える (ID は見本のまま)。
                // その記録は利用者の実感として残し、入れ直す見本と ID がぶつからないように新しい ID にする
                feeling.id = FeelingRecord.ID()
            }
            userFeltDates.insert(feeling.feltDate)
        }
        for meal in samples.meals {
            modelContext.insert(meal)
        }
        for walk in samples.walks {
            modelContext.insert(walk)
        }
        for stool in samples.stools {
            modelContext.insert(stool)
        }
        for feeling in samples.feelings where !userFeltDates.contains(feeling.feltDate) {
            modelContext.insert(feeling)
        }
        try modelContext.save()
    }

    /// 端末に保存した記録を、記録の型の一覧 (`recordModelTypes`) の全ての型について全部消す。
    func deleteAllRecords(modelContext: ModelContext) throws {
        for recordModelType in recordModelTypes {
            try deleteAll(recordModelType: recordModelType, modelContext: modelContext)
        }
        try modelContext.save()
    }

    /// 1 つの記録の型の記録を全部消す (保存はしない)。`recordModelTypes` の要素の型を開いて呼ぶため、型ごとに分けた関数にしている。
    private func deleteAll<Record: PersistentModel>(recordModelType: Record.Type, modelContext: ModelContext) throws {
        for record in try modelContext.fetch(FetchDescriptor<Record>()) {
            modelContext.delete(record)
        }
    }
#endif
