import Foundation

/// 食べたもの 1 件に含まれる食物繊維の量 (g) を、画面に出す小数 1 桁の文字で返す。同梱のデータに無い食材の記録と、量を入れずに記録した食べたものは nil。
func fiberGramsText(meal: MealRecord, master: Master) -> String? {
    guard let food = food(id: meal.foodID, master: master), let grams = meal.grams else {
        return nil
    }
    return String(format: "%.1f", fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: grams))
}

/// 食べたもの 1 件で集まる菌と、その数 (匹) を、食材 → 栄養素 → 腸内細菌 の線の順に返す。記録の画面の菌の札に使う (数は画面に出さない。issue #121)。
/// 数は `collectedBacteria(meal:master:tuning:)` の端数を四捨五入した整数。四捨五入で 0 匹になる菌 (ごく少ない量) は、集まったと読めないよう返さない。
/// 集まらない食材 (印の無い食材・同梱のデータに無い食材) は空。
func displayedCollectedBacteria(meal: MealRecord, master: Master, tuning: Tuning) -> [(bacterium: Bacterium, count: Int)] {
    guard let food = food(id: meal.foodID, master: master) else {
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
    .filter { $0.count > 0 }
}

/// 食材の一覧を名前で絞り込み、`foods` の順のまま返す。空白 (全角を含む) で区切った語が全て名前か、ほかの呼び名 (`Food.searchNames`) の 1 つに含まれる食材に当たる
/// (「りんご じゃむ」で「りんご ジャム」に、「薄力粉」で「小麦粉」に当たるように)。空白だけの文字は絞り込まない。ひらがなとカタカナ、全角と半角、大文字と小文字を区別しない。
func matchingFoods(query: String, foods: [Food]) -> [Food] {
    /// ひらがなをカタカナに寄せた文字を返す (「よーぐると」で「ヨーグルト」を見つけるため)
    func katakanaNormalized(text: String) -> String {
        text.applyingTransform(.hiraganaToKatakana, reverse: false) ?? text
    }
    let words = query.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.map { katakanaNormalized(text: $0) }
    guard !words.isEmpty else {
        return foods
    }
    return foods.filter { food in
        ([food.name] + (food.searchNames ?? [])).map { katakanaNormalized(text: $0) }.contains { name in
            words.allSatisfy { name.range(of: $0, options: [.caseInsensitive, .widthInsensitive]) != nil }
        }
    }
}

/// 食べた量の上限 (g)。1 回の食事で 1 つの食材を 10 kg より多く食べることは無く、菌の数を整数にする時に Int の範囲を超えない大きさに抑えるため
private let mealGramsUpperBound = 10_000.0

/// 食べた量の入力を g の数にする。小数点は「.」と「,」のどちらも読む (小数をカンマで書く地域では、数字のキーボードが「,」を出すため)。0 以下・上限 (10000 g) より大きい・数でない・無限は nil。
func parseGrams(text: String) -> Double? {
    guard let grams = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")), grams.isFinite, grams > 0, grams <= mealGramsUpperBound else {
        return nil
    }
    return grams
}

/// 食べた量の入力のまま保存できるかを返す。空白だけの入力は量を入れていない記録として保存できる。それ以外は `parseGrams(text:)` が g の数にできる時だけ保存できる。
func isMealGramsInputSavable(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parseGrams(text: text) != nil
}

/// 量を直す画面の保存のボタンで、今の入力で量を書き換えてよいかを返す。一度保存した画面 (`isSaved` が true) では、閉じる動きの間にもう一度押されても書き換えない (量を 2 回書き換えて Widget に 2 回描き直しを頼まないため)。
func canSaveMeal(isSaved: Bool, gramsText: String) -> Bool {
    !isSaved && isMealGramsInputSavable(text: gramsText)
}

/// 活動の時間 (歩いた時間と、利用者が足した種類の時間) の保存のボタンで記録として入れる分の数を返す。一度保存した画面 (`isSaved` が true) と、`parseMinutes(text:)` が読めない入力では nil (入れない)。
func activityMinutesToSave(isSaved: Bool, text: String) -> Int? {
    isSaved ? nil : parseMinutes(text: text)
}

/// 記録の画面の、歩いた記録の区切りの名前。利用者が足す種類にこの名前を付けると区切りの見分けがつかないため、`customActivityKindNameToSave` も読む
let walkActivityTitle = "歩いた時間"

/// 利用者が足す活動の種類の名前の上限 (文字)。20 文字: 記録の画面の区切りの見出し (13pt の文字) に、幅 375pt の iPhone で右の「＋」と並べて 1 行に収まる長さ
private let customActivityKindNameUpperBound = 20

/// 活動の種類を足す画面の保存のボタンで、種類として足す名前 (前後の空白を除いた名前) を返す。
/// 一度保存した画面 (`isSaved` が true)・空・上限 (20 文字) より長い名前・足してある種類 (`existingNames`) か歩いた記録の区切りと同じ名前では nil (足さない)。
func customActivityKindNameToSave(isSaved: Bool, text: String, existingNames: [String]) -> String? {
    let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !isSaved, !name.isEmpty, name.count <= customActivityKindNameUpperBound, name != walkActivityTitle, !existingNames.contains(name) else {
        return nil
    }
    return name
}

/// 歩いた時間の上限 (分)。1 日に歩ける時間は 1 日の長さを超えないため。AI の投稿の依頼で送る 1 日の合計の上限にも使う (`gutPostRequest`)
let walkMinutesUpperBound = 24 * 60

/// 活動の時間の入力を分の数にする。整数でない・0 以下・1 日の分数 (1440) を超える時は nil。
func parseMinutes(text: String) -> Int? {
    guard let minutes = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), (1...walkMinutesUpperBound).contains(minutes) else {
        return nil
    }
    return minutes
}

/// 食材 1 つ分の量の目安を、量を直す画面に出す文字にする (例: 「目安: 1 本で約 162 g (皮や根元など食べない部分を除いた重さ)」)。
/// 重さは、出どころの表の 1 つ分の重さから成分表の廃棄率の分を除いた、食べる部分の重さ (入れる量は食べた量のため) を、整数の g に四捨五入する。廃棄率が 0 の食材には括弧の説明を付けない。
func amountGuideText(guide: FoodAmountGuide) -> String {
    let text = "目安: \(guide.unit)で約 \(String(format: "%.0f", (guide.grossGrams * (100 - guide.refusePercent) / 100).rounded())) g"
    return guide.refusePercent > 0 ? text + " (皮や根元など食べない部分を除いた重さ)" : text
}

/// 量を直す画面の入力欄に最初に入れておく文字。保存した量を丸めずに表し、`parseGrams(text:)` で読み直すと同じ量に戻る。整数の量は小数点を付けない。量を入れていない記録は空にする。
func mealGramsInputText(grams: Double?) -> String {
    grams.map { $0 == $0.rounded() ? String(format: "%.0f", $0) : "\($0)" } ?? ""
}

/// 食材を選ぶ画面で `tappedFoodID` の行を押した後の、印の付いている食材の ID (印を付けた順) を返す。印が無ければ最後に足し、付いていれば外す。
func foodIDsAfterTap(markedFoodIDs: [Food.ID], tappedFoodID: Food.ID) -> [Food.ID] {
    markedFoodIDs.contains(tappedFoodID) ? markedFoodIDs.filter { $0 != tappedFoodID } : markedFoodIDs + [tappedFoodID]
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

/// 日付が変わった時に、記録の画面で選ぶ日を返す。変わる前の今日 `previousToday` を選んでいた時は新しい今日 `today`、ほかの日を選んでいた時はその日のまま。
func selectedDayAfterDateChange(selectedDay: Date, previousToday: Date, today: Date) -> Date {
    selectedDay == previousToday ? today : selectedDay
}

/// 実感の入力を作り直すかを見分ける値を返す。保存済みの実感 (無ければ nil) の記録と 3 つの値が変わった時だけ違う値になる。
func feelingFormIdentity(savedFeeling: FeelingRecord?) -> String {
    guard let savedFeeling else {
        return "none"
    }
    return "\(savedFeeling.id)-\(savedFeeling.bellyLightness)-\(savedFeeling.skinCondition)-\(savedFeeling.mood)"
}

/// 記録の画面で選んでいる日を `days` 日動かした日 (その日の 0 時) を返す。今日より先になる時は nil。
/// 動かした後にその日の 0 時に寄せる (日を選んだ後に端末の時間帯が変わると、選んでいる日が新しい時間帯の 0 時でなくなり、そのまま 1 日足すと今日の 0 時より後になって今日へ戻れないため)。
func movedSelectedDay(selectedDay: Date, days: Int, now: Date, calendar: Calendar) -> Date? {
    guard let movedDateTime = calendar.date(byAdding: .day, value: days, to: selectedDay) else {
        return nil
    }
    let movedDay = calendar.startOfDay(for: movedDateTime)
    return movedDay <= calendar.startOfDay(for: now) ? movedDay : nil
}

/// うんちを足した時にフォローしている人へ知らせる、そのうんちで旅立った菌の数を返す。`selectedDay` が今日でない (前の日に足したうんち) 時は知らせないため nil。
/// 数は、そのうんちを足した後と足す前の、その日の旅立った菌の数の差 (その日 2 回目のうんちで、1 回目の分を重ねて知らせないため。documents/DIRECTION.md「決めたこと」)。
/// `newStool` は足したばかりのうんちで、`stools` (@Query の並び) に入っていても入っていなくても同じ数になる
func stoolNoticeDepartedCount(
    selectedDay: Date, now: Date, calendar: Calendar, meals: [MealRecord], stools: [StoolRecord], newStool: StoolRecord, master: Master, tuning: Tuning
) -> Int? {
    guard calendar.isDate(selectedDay, inSameDayAs: now) else { return nil }
    let stoolsBefore = stools.filter { $0.id != newStool.id }
    let interval = dayInterval(date: selectedDay, calendar: calendar)
    return departedBacteriaCount(meals: meals, stools: stoolsBefore + [newStool], interval: interval, master: master, tuning: tuning)
        - departedBacteriaCount(meals: meals, stools: stoolsBefore, interval: interval, master: master, tuning: tuning)
}
