import SwiftUI

/// ふりかえりの画面の中身。`today` で終わる 7 日を横に並べ、食物繊維の量・集めた菌・歩いた時間・お通じ・実感の行を日の列が縦にそろう形で出し、
/// その下にお通じのあった日ごとの、その日までの N 日間 (N は調整値 `lookbackDaysBeforeStool`) のまとめを出す。
/// 記録を並べるだけで、食事とお通じの因果を示す文・アドバイスの文は出さない (`documents/PROJECT.md` の「表現の制約」)。
/// 文字の大きさ・余白・角丸は、見本 (`documents/design/mock-2026-12-04/index.html`) の同じ要素の px を目安にした pt の値。
/// 記録と同梱のデータと調整値を引数で受け取り、保存データの入れ物に触れないため、テストが記録を渡して描ける。
struct ReviewWeekView: View {
    /// 食べたもの (全期間)
    let meals: [MealRecord]
    /// 歩いた記録 (全期間)
    let walks: [WalkRecord]
    /// お通じ (全期間)
    let stools: [StoolRecord]
    /// 実感 (全期間)
    let feelings: [FeelingRecord]
    /// 同梱のデータ
    let master: Master
    /// 調整値
    let tuning: Tuning
    /// 並べる 7 日の最後の日
    let today: Date
    /// 日の境目と曜日を決める calendar
    let calendar: Calendar

    /// 画面の見出し、7 日の表、お通じまでの N 日間のまとめ
    var body: some View {
        let days = daysInInterval(interval: oneWeekInterval(now: today, calendar: calendar), calendar: calendar)
        let stoolDayIndices = stoolDayIndicesNewestFirst(days: days, stools: stools, calendar: calendar)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(AppTab.review.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("screen_title_\(AppTab.review.id)")
                Spacer()
                Text("1 週間")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
            }
            .padding(.horizontal, 4)
            .padding(.top, 16)
            weekTable(days: days, highlightedDays: lookbackHighlightedDays(days: days, stools: stools, lookbackDays: tuning.lookbackDaysBeforeStool, calendar: calendar))
            if stoolDayIndices.isEmpty {
                Text("お通じを記録した日には\nその日までの \(tuning.lookbackDaysBeforeStool) 日間のまとめが出ます")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("review_lookback_empty")
            }
            ForEach(stoolDayIndices, id: \.self) { dayIndex in
                lookbackCard(stoolDay: days[dayIndex], dayIndex: dayIndex)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 16)
    }

    /// 行の名前の列と、日ごとの列。`highlightedDays` の列 (最後のお通じの日までの N 日間) に背景を敷く。
    private func weekTable(days: [Date], highlightedDays: [Date]) -> some View {
        // 棒の高さの基準 (その週の最大の日の量)。日の列ごとに求め直さないよう、表で 1 回だけ求める
        // 日が無い時は最大も無く、記録の無い週と同じ 0 g として扱う
        let maxFiberGrams = days.map { fiberGrams(meals: meals, interval: dayInterval(date: $0, calendar: calendar), master: master) }.max() ?? 0
        // お通じの行の高さは、1 日のお通じの回数の最大に合わせる (回数の多い日も列からはみ出さないように)。記録が無い週でも 1 回分の高さを取る
        let stoolRowHeight = CGFloat(max(1, maxStoolCountOfDay(days: days, stools: stools, calendar: calendar))) * ReviewRowHeight.stoolMark
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                rowLabel(title: "", height: ReviewRowHeight.header)
                rowLabel(title: "食物繊維 g", height: ReviewRowHeight.fiber)
                rowLabel(title: "集めた菌 匹", height: ReviewRowHeight.bacteria)
                rowLabel(title: "歩いた 分", height: ReviewRowHeight.walk)
                rowLabel(title: "お通じ", height: stoolRowHeight)
                rowLabel(title: "おなかの軽さ", height: ReviewRowHeight.feeling)
                rowLabel(title: "肌の調子", height: ReviewRowHeight.feeling)
                rowLabel(title: "気分", height: ReviewRowHeight.feeling)
            }
            // 64pt: 最も長い行の名前「おなかの軽さ」が 10pt の文字で 1 行に収まる幅
            .frame(width: 64, alignment: .leading)
            ForEach(Array(days.enumerated()), id: \.element) { index, day in
                dayColumn(day: day, index: index, maxFiberGrams: maxFiberGrams, stoolRowHeight: stoolRowHeight)
                    .frame(maxWidth: .infinity)
                    .background {
                        if highlightedDays.contains(day) {
                            Rectangle().fill(Palette.lookback)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("review_day_\(index)")
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line, lineWidth: 1))
    }

    /// 行の名前。
    private func rowLabel(title: String, height: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 10))
            .foregroundStyle(Palette.sub)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: height, alignment: .center)
    }

    /// 1 日の列。上から曜日と日付・食物繊維の量・集めた菌・歩いた時間・お通じ・実感の 3 項目。
    private func dayColumn(day: Date, index: Int, maxFiberGrams: Double, stoolRowHeight: CGFloat) -> some View {
        let interval = dayInterval(date: day, calendar: calendar)
        let dayFiberGrams = fiberGrams(meals: meals, interval: interval, master: master)
        let dayCollectedBacteria = collectedBacteriaTotal(meals: meals, stools: stools, interval: interval, master: master, tuning: tuning)
        let dayWalkMinutes = walkMinutes(walks: walks, interval: interval)
        let dayStools = stoolsInInterval(stools: stools, interval: interval)
        let dayFeeling = feelingOfDay(feelings: feelings, day: day, calendar: calendar)
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(weekdaySymbol(day: day))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Text("\(calendar.component(.month, from: day))/\(calendar.component(.day, from: day))")
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.sub)
            }
            .frame(height: ReviewRowHeight.header)

            VStack(spacing: 2) {
                Spacer(minLength: 0)
                Text("\(Int(dayFiberGrams.rounded()))")
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.sub)
                    .accessibilityIdentifier("review_fiber_\(index)")
                // 棒の高さは、その週の最大の日を行の高さから文字の分を引いた高さにそろえる。記録の無い日も 2pt の線を出し、日の列があることを見せる
                // 幅 16pt は見本の棒の幅。18pt は棒の上の数の文字 (9pt) と間の余白の分
                RoundedRectangle(cornerRadius: 3)
                    .fill(dayFiberGrams > 0 ? Palette.green : Palette.empty)
                    .frame(width: 16, height: maxFiberGrams > 0 && dayFiberGrams > 0 ? max(2, (ReviewRowHeight.fiber - 18) * dayFiberGrams / maxFiberGrams) : 2)
            }
            .frame(height: ReviewRowHeight.fiber)

            Group {
                if dayCollectedBacteria > 0 {
                    Text("\(Int(dayCollectedBacteria.rounded()))")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        // 30pt: 3 桁の数が 9pt の文字で収まる丸の大きさ。0.85: 見本の丸の濃さ (少し透けて背景の色が見える)
                        .frame(width: 30, height: 30)
                        .background(Palette.collectedBacteria.opacity(0.85), in: Circle())
                } else {
                    emptyMark
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Int(dayCollectedBacteria.rounded()))")
            .accessibilityIdentifier("review_bacteria_\(index)")
            .frame(height: ReviewRowHeight.bacteria)

            Group {
                if dayWalkMinutes > 0 {
                    Text("\(dayWalkMinutes)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        // 26 × 18pt: 3 桁の分が 9pt の文字で収まる札の大きさ
                        .frame(width: 26, height: 18)
                        .background(Palette.walk, in: RoundedRectangle(cornerRadius: 4))
                } else {
                    emptyMark
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(dayWalkMinutes)")
            .accessibilityIdentifier("review_walk_\(index)")
            .frame(height: ReviewRowHeight.walk)

            VStack(spacing: 2) {
                if dayStools.isEmpty {
                    emptyMark
                } else {
                    ForEach(dayStools, id: \.id) { stool in
                        Text(stool.form.title)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 2)
                            .frame(maxWidth: .infinity)
                            .frame(height: ReviewRowHeight.stoolMark - 2)
                            .background(Palette.stool, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(dayStools.map(\.form.title).joined(separator: " "))
            .accessibilityIdentifier("review_stool_\(index)")
            .frame(height: stoolRowHeight)

            feelingMark(value: dayFeeling?.bellyLightness, identifier: "review_belly_\(index)")
            feelingMark(value: dayFeeling?.skinCondition, identifier: "review_skin_\(index)")
            feelingMark(value: dayFeeling?.mood, identifier: "review_mood_\(index)")
        }
    }

    /// 実感の 1 項目 (1〜5)。値が大きいほど濃い丸に数を出す。記録の無い日は `emptyMark`。
    private func feelingMark(value: Int?, identifier: String) -> some View {
        Group {
            if let value {
                Text("\(value)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    // 18pt: 1 桁の数が 9pt の文字で収まる丸の大きさ (実感の行の高さ 24pt に収まる)
                    .frame(width: 18, height: 18)
                    // 0.2: 5 段階の 1 を 0.2、5 を 1.0 の濃さにする
                    .background(Palette.add.opacity(0.2 * Double(value)), in: Circle())
            } else {
                emptyMark
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map(String.init) ?? "")
        .accessibilityIdentifier(identifier)
        .frame(height: ReviewRowHeight.feeling)
    }

    /// 記録の無い日の印 (見本の灰色の短い線)。
    private var emptyMark: some View {
        // 6 × 2pt: 見本の記録の無い日の短い線の大きさ
        Rectangle().fill(Palette.empty).frame(width: 6, height: 2)
    }

    /// お通じのあった日 `stoolDay` までの N 日間のまとめ。食物繊維の量の 1 日平均と、集めた菌の数の合計を出す。
    private func lookbackCard(stoolDay: Date, dayIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(calendar.component(.month, from: stoolDay))/\(calendar.component(.day, from: stoolDay)) (\(weekdaySymbol(day: stoolDay))) のお通じまでの \(tuning.lookbackDaysBeforeStool) 日間")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.sub)
            HStack(spacing: 6) {
                lookbackValue(
                    value: String(format: "%.1f g", lookbackAverageFiberGrams(meals: meals, stoolDay: stoolDay, lookbackDays: tuning.lookbackDaysBeforeStool, master: master, calendar: calendar)),
                    caption: "食物繊維 1 日平均",
                    identifier: "review_lookback_fiber_\(dayIndex)"
                )
                lookbackValue(
                    value: "\(lookbackCollectedBacteriaTotal(meals: meals, stools: stools, stoolDay: stoolDay, lookbackDays: tuning.lookbackDaysBeforeStool, master: master, tuning: tuning, calendar: calendar)) 匹",
                    caption: "集めた菌",
                    identifier: "review_lookback_bacteria_\(dayIndex)"
                )
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review_lookback_\(dayIndex)")
    }

    /// まとめの 1 項目。大きな数と、その下の小さな説明。
    private func lookbackValue(value: String, caption: String, identifier: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .accessibilityIdentifier(identifier)
            Text(caption)
                .font(.system(size: 10.5))
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity)
    }

    /// `day` の曜日の 1 文字 (日〜土)。
    private func weekdaySymbol(day: Date) -> String {
        // 端末の言語によらず日本語の曜日を出す (画面の文言が日本語だけのため)
        ["日", "月", "火", "水", "木", "金", "土"][calendar.component(.weekday, from: day) - 1]
    }
}

/// ふりかえりの表の行の高さ (pt)。名前の列と日の列で同じ高さを使い、行を横にそろえる。
private enum ReviewRowHeight {
    /// 曜日と日付の行
    static let header: CGFloat = 32
    /// 食物繊維の量の棒の行。見本の棒の最大の高さ (約 46px) と数の文字が入る高さ
    static let fiber: CGFloat = 64
    /// 集めた菌の丸の行
    static let bacteria: CGFloat = 38
    /// 歩いた時間の行
    static let walk: CGFloat = 28
    /// お通じ 1 回分の印の高さ。お通じの行は 1 日の回数の最大 × この高さ
    static let stoolMark: CGFloat = 18
    /// 実感の 1 項目の行
    static let feeling: CGFloat = 24
}
