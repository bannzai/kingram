#if DEVELOPER_MENU
    import Foundation
    import SwiftData

    /// 見本の記録の ID。何番目の見本かから毎回同じ UUID を作る (入れ直した時に前の見本を見分けて置き換えるため)。
    /// 先頭の 7 バイトは "KINGRAM" の ASCII で、利用者が入れた記録の UUID (乱数) とぶつからない。
    func sampleRecordID(sampleIndex: Int) -> UUID {
        UUID(uuid: (0x4B, 0x49, 0x4E, 0x47, 0x52, 0x41, 0x4D, 0, 0, 0, 0, 0, 0, 0, UInt8((sampleIndex >> 8) & 0xFF), UInt8(sampleIndex & 0xFF)))
    }

    /// 見本の実感の ID。実感の日 (`feltDate`) から毎回同じ UUID を作る。先頭の 7 バイトは `sampleRecordID` と同じ "KINGRAM" で、8 バイト目の 1 で実感の見本だと分け、
    /// 末尾の 4 バイトに 1970-01-01 からの日数を入れる。日ごとに違う ID になるため、日をまたいで見本を入れ直しても前の日の実感と ID がぶつからない。
    func sampleFeelingID(feltDate: Date) -> UUID {
        let days = UInt32(clamping: daysSince1970(feltDate: feltDate))
        return UUID(uuid: (0x4B, 0x49, 0x4E, 0x47, 0x52, 0x41, 0x4D, 1, 0, 0, 0, 0, UInt8((days >> 24) & 0xFF), UInt8((days >> 16) & 0xFF), UInt8((days >> 8) & 0xFF), UInt8(days & 0xFF)))
    }

    /// 実感の日 (UTC の 0 時) の、1970-01-01 からの日数。
    private func daysSince1970(feltDate: Date) -> Int {
        // 86,400 秒: 実感の日は UTC の 0 時で持ち、UTC にはうるう秒を数えない Date の 1 日は常にこの秒数のため
        Int((feltDate.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// 実感の日の見本の値 (おなかの軽さ・肌の調子・気分)。日だけから決まり、いつ見本を入れたかによらない。
    /// そのため、見本の ID の実感の値がこの値と違えば、利用者が付け直した実感だと見分けられる。
    func sampleFeelingValues(feltDate: Date) -> (bellyLightness: Int, skinCondition: Int, mood: Int) {
        // 1 週間で値が変わるように 7 通りを日ごとに回す (おなかが軽い日も重い日もある 1 週間にするため)
        [(4, 3, 4), (2, 3, 3), (3, 3, 4), (4, 4, 5), (2, 2, 3), (3, 4, 4), (5, 4, 4)][daysSince1970(feltDate: feltDate) % 7]
    }

    /// 今日から 6 日前までの 7 日分の見本の記録 (食べたもの・歩いた・お通じ・実感) を作る。
    /// 同じ `now` なら同じ ID・同じ値の記録を返す。食材は同梱の Master.json の食材 (成分表の食品番号) から選んだ。
    /// 見本は開発者メニューのあるビルド (`DEVELOPER_MENU`) だけで使うため、App Store 配布のビルドに入る同梱のファイルではなくコードに置く。
    // calendar の既定値 .current: 端末の時間帯の日の区切りで記録する本番の画面と同じ日にするため (テストは UTC の暦を渡す)
    func makeSampleRecords(now: Date, calendar: Calendar = .current) -> (meals: [MealRecord], walks: [WalkRecord], stools: [StoolRecord], feelings: [FeelingRecord]) {
        /// 日ごとの歩いた時間 (分)。0 の日は歩いた記録を入れない (歩かない日もある 1 週間にするため)
        let walkMinutes = [30, 20, 45, 0, 25, 40, 15]
        /// 日ごとのお通じ。nil の日はお通じが無い (旅立ちが無い日もある 1 週間にするため)
        let stools: [(hour: Int, minute: Int, form: StoolForm)?] = [(7, 40, .banana), nil, (8, 10, .hard), (7, 20, .banana), nil, (9, 0, .soft), (7, 30, .banana)]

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
            let sampleFeltDate = feltDate(dateTime: day, timeZone: calendar.timeZone)
            let values = sampleFeelingValues(feltDate: sampleFeltDate)
            records.feelings.append(
                FeelingRecord(id: sampleFeelingID(feltDate: sampleFeltDate), feltDate: sampleFeltDate, bellyLightness: values.bellyLightness, skinCondition: values.skinCondition, mood: values.mood)
            )
        }
        return records
    }

    /// 見本の記録を入れる。前に入れた見本 (見本の ID の記録) を消してから入れ直すため、いつ何回入れても見本は直近 7 日の 1 組になる。利用者が入れた記録は消さない。
    /// 実感は 1 日 1 件で、利用者が見本の日に実感を付け直すと見本の記録の値が書き換わる (ID は見本のまま)。値が見本の値 (`sampleFeelingValues`) と違う見本の ID の実感は、
    /// 利用者の実感として新しい ID にして残し、利用者の実感がある日には見本の実感を入れない。
    /// 見本の ID のまま値も見本と同じ実感は、利用者が同じ値で付け直したものでも見本として扱う (直近 7 日から外れると消える)。
    /// saveFeeling は ID を変えずに値を書き換えるため、保存データでは手を付けていない見本と見分けられない。
    // calendar の既定値 .current: 端末の時間帯の日の区切りで記録する本番の画面と同じ日にするため (テストは UTC の暦を渡す)
    func replaceSampleRecords(modelContext: ModelContext, now: Date, calendar: Calendar = .current) throws {
        let samples = makeSampleRecords(now: now, calendar: calendar)
        let sampleIDs = Set(samples.meals.map(\.id) + samples.walks.map(\.id) + samples.stools.map(\.id))
        for meal in try modelContext.fetch(FetchDescriptor<MealRecord>()) where sampleIDs.contains(meal.id) {
            modelContext.delete(meal)
        }
        for walk in try modelContext.fetch(FetchDescriptor<WalkRecord>()) where sampleIDs.contains(walk.id) {
            modelContext.delete(walk)
        }
        for stool in try modelContext.fetch(FetchDescriptor<StoolRecord>()) where sampleIDs.contains(stool.id) {
            modelContext.delete(stool)
        }
        var userFeltDates: Set<Date> = []
        for feeling in try modelContext.fetch(FetchDescriptor<FeelingRecord>()) {
            if feeling.id == sampleFeelingID(feltDate: feeling.feltDate) {
                if (feeling.bellyLightness, feeling.skinCondition, feeling.mood) == sampleFeelingValues(feltDate: feeling.feltDate) {
                    modelContext.delete(feeling)
                    continue
                }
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
