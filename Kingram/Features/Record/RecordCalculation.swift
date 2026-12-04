import Foundation
import SwiftData

/// 食べたもの 1 件に含まれる食物繊維の量 (g) を、画面に出す小数 1 桁の文字で返す。同梱のデータに無い食材の記録は nil。
func fiberGramsText(meal: MealRecord, master: Master) -> String? {
    guard let food = master.foods.first(where: { $0.id == meal.foodID }) else {
        return nil
    }
    return String(format: "%.1f", fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: meal.grams))
}

/// 食べたもの 1 件で集まる菌と、画面に出す数 (匹) を、食材 → 栄養素 → 腸内細菌 の線の順に返す。
/// 数は `collectedBacteria(meal:master:tuning:)` の端数を四捨五入した整数。集まらない食材 (印の無い食材・同梱のデータに無い食材) は空。
func displayedCollectedBacteria(meal: MealRecord, master: Master, tuning: Tuning) -> [(bacterium: Bacterium, count: Int)] {
    guard let food = master.foods.first(where: { $0.id == meal.foodID }) else {
        return []
    }
    // 菌ごとに引く数の表。クロージャの中に畳むと菌の数だけ計算し直すため、先に 1 回だけ求める
    let collectedCounts = collectedBacteria(meal: meal, master: master, tuning: tuning)
    return reachableBacteriumIDs(food: food, master: master).compactMap { bacteriumID in
        guard let count = collectedCounts[bacteriumID], let bacterium = master.bacteria.first(where: { $0.id == bacteriumID }) else {
            return nil
        }
        return (bacterium, Int(count.rounded()))
    }
}

/// 食材の一覧を名前で絞り込む。空白だけの文字は絞り込まない。ひらがなとカタカナ、全角と半角、大文字と小文字を区別しない。
func matchingFoods(query: String, foods: [Food]) -> [Food] {
    let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedQuery.isEmpty else {
        return foods
    }
    /// ひらがなをカタカナに寄せた文字を返す (「よーぐると」で「ヨーグルト」を見つけるため)
    func katakanaNormalized(text: String) -> String {
        text.applyingTransform(.hiraganaToKatakana, reverse: false) ?? text
    }
    return foods.filter { katakanaNormalized(text: $0.name).range(of: katakanaNormalized(text: trimmedQuery), options: [.caseInsensitive, .widthInsensitive]) != nil }
}

/// 食べた量の上限 (g)。1 回の食事で 1 つの食材を 10 kg より多く食べることは無く、菌の数を整数にする時に Int の範囲を超えない大きさに抑えるため
private let mealGramsUpperBound = 10_000.0

/// 食べた量の入力を g の数にする。0 以下・上限 (10000 g) より大きい・数でない・無限は nil。
func parseGrams(text: String) -> Double? {
    guard let grams = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), grams.isFinite, grams > 0, grams <= mealGramsUpperBound else {
        return nil
    }
    return grams
}

/// 歩いた時間の上限 (分)。1 日に歩ける時間は 1 日の長さを超えないため
private let walkMinutesUpperBound = 24 * 60

/// 歩いた時間の入力を分の数にする。整数でない・0 以下・1 日の分数 (1440) を超える時は nil。
func parseMinutes(text: String) -> Int? {
    guard let minutes = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), (1...walkMinutesUpperBound).contains(minutes) else {
        return nil
    }
    return minutes
}

/// 食べた量 (g) を画面に出す文字にする。整数なら小数を付けず、端数があれば小数 1 桁にする。
func gramsText(grams: Double) -> String {
    grams == grams.rounded() ? String(format: "%.0f", grams) : String(format: "%.1f", grams)
}

/// 画面で選んでいる日に記録を入れる時の日時を返す。今日なら今の時刻、ほかの日ならその日の、今と同じ時刻。
func recordDateTime(selectedDay: Date, now: Date, calendar: Calendar) -> Date {
    if calendar.isDate(selectedDay, inSameDayAs: now) {
        return now
    }
    let time = calendar.dateComponents([.hour, .minute, .second], from: now)
    // 0 時 0 分 0 秒: dateComponents で求めた要素は必ず値を持ち、nil になるのは作りの誤りの時だけのため、その日の始まりに寄せる
    return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: selectedDay) ?? calendar.startOfDay(for: selectedDay)
}

/// `date` を含む 1 日 (その日の 0 時以上、次の日の 0 時未満) を返す。
func dayInterval(date: Date, calendar: Calendar) -> DateInterval {
    // 24 時間: Calendar が日の区間を返せない時 (作りの誤りの時だけ) に、その日の始まりから 1 日分とみなすため
    calendar.dateInterval(of: .day, for: date) ?? DateInterval(start: calendar.startOfDay(for: date), duration: 24 * 60 * 60)
}

/// `selectedDay` の日の実感を保存する。その日の実感が既にあれば書き換え、無ければ 1 件足す。何回呼んでもその日の実感は 1 件。
/// その日の実感は、日の 0 時との一致ではなくその日の区間で探す (保存した後に端末の時間帯が変わると、保存した 0 時と今の時間帯の 0 時がずれるため)。
func saveFeeling(selectedDay: Date, bellyLightness: Int, skinCondition: Int, mood: Int, calendar: Calendar, context: ModelContext) throws {
    let interval = dayInterval(date: selectedDay, calendar: calendar)
    let start = interval.start
    let end = interval.end
    if let record = try context.fetch(FetchDescriptor<FeelingRecord>(predicate: #Predicate { $0.feltDate >= start && $0.feltDate < end })).first {
        record.bellyLightness = bellyLightness
        record.skinCondition = skinCondition
        record.mood = mood
    } else {
        context.insert(FeelingRecord(feltDate: start, bellyLightness: bellyLightness, skinCondition: skinCondition, mood: mood))
    }
    try context.save()
}

/// 実感の保存のボタンを押せるかを返す。3 つとも選んでいて、保存済みの実感 (無ければ nil) と 1 つでも違う時だけ押せる。
func canSaveFeeling(savedFeeling: FeelingRecord?, bellyLightness: Int?, skinCondition: Int?, mood: Int?) -> Bool {
    guard let bellyLightness, let skinCondition, let mood else {
        return false
    }
    return savedFeeling?.bellyLightness != bellyLightness || savedFeeling?.skinCondition != skinCondition || savedFeeling?.mood != mood
}

/// 日付が変わった時に、記録の画面で選ぶ日を返す。変わる前の今日 `previousToday` を選んでいた時は新しい今日 `today`、ほかの日を選んでいた時はその日のまま。
func selectedDayAfterDateChange(selectedDay: Date, previousToday: Date, today: Date) -> Date {
    selectedDay == previousToday ? today : selectedDay
}
