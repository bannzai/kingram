import Foundation
import Testing

@testable import Kingram

/// 記録の画面に出す値と、入力の読み取り・記録の日時・日付が変わった時の選び直し・実感の入力を作り直す値・日を動かす計算のテスト。実感の保存は FeelingDayTests が確かめる。
@MainActor
struct RecordCalculationTests {
    /// 同梱のデータ。期待値は Master.json の値 (日本食品標準成分表の食物繊維総量) から手で計算した
    let master: Master
    /// `documents/DIRECTION.md`「調整値」の仮の既定値 (食物繊維 1 g あたり 4 匹・補菌の食材 10 g あたり 0.7 匹)
    let tuning = Tuning(
        bacteriaPerFiberGram: 4,
        bacteriaPerTenGramsOfAddFood: 0.7,
        bacteriaPerTenGramsOfGrowFoodWithoutFiber: 0.7,
        bacteriaPerBacteriumOfMealWithoutGrams: 1,
        stoolDepartureRatio: 0.3,
        lookbackDaysBeforeStool: 3,
        drawnBacteriaLimit: 200,
        bacteriumScale: 1,
        wiggleSecondsLowerBound: 2.5,
        wiggleSecondsUpperBound: 6.5,
        gutPostsPerOpen: 12,
        widgetDrawnBacteriaLimit: 60,
        widgetBacteriumScale: 2,
        connectionDimmedNodeOpacity: 0.35,
        stoolRainEmojiCount: 100,
        stoolRainSeconds: 3.0
    )
    /// 日付の計算に使う暦。実行する端末の時間帯で結果が変わらないように東京に固定する
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    /// 同梱のデータを読む
    init() throws {
        master = try loadBundledJSON(type: Master.self, resource: "Master")
    }

    /// 東京の時間帯で `year` 年 `month` 月 `day` 日 `hour` 時 `minute` 分の日時を返す
    func date(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - 食物繊維の量の文字

    /// ごぼう (100 g あたり 5.7 g) を 100 g → 5.7 g。
    @Test func burdockHundredGramsShowsBundledFiber() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06084", grams: 100), master: master) == "5.7")
    }

    /// にんにく (100 g あたり 6.2 g) を 45 g → 2.79 g → 小数 1 桁で 2.8 g。
    @Test func garlicFortyFiveGramsRoundsToOneDecimal() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06223", grams: 45), master: master) == "2.8")
    }

    /// 納豆 (100 g あたり 9.5 g) を 45 g → 4.275 g → 4.3 g。補菌の食材でも食物繊維の量は出す。
    @Test func nattoShowsFiberToo() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:04046", grams: 45), master: master) == "4.3")
    }

    /// 0 g → 0.0 g。
    @Test func zeroGramsShowsZeroFiber() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06084", grams: 0), master: master) == "0.0")
    }

    /// 同梱のデータに無い食材の記録は、食物繊維の量を出さない。
    @Test func unknownFoodShowsNoFiber() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:test:removed", grams: 100), master: master) == nil)
    }

    /// 量を入れずに記録した食べたものは、食物繊維の量を出さない (量が無いと求められないため)。
    @Test func mealWithoutGramsShowsNoFiber() {
        #expect(fiberGramsText(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06084", grams: nil), master: master) == nil)
    }

    // MARK: - 集まる菌と数

    /// 量の無いごぼうは、たどれる 7 つの菌に調整値の 1 匹ずつを、線の順に出す。
    @Test func burdockWithoutGramsShowsOneOfEachBacterium() {
        #expect(
            displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06084", grams: nil), master: master, tuning: tuning).map { "\($0.bacterium.id) \($0.count)" }
                == [
                    "bacterium:genus:bifidobacterium 1", "bacterium:genus:lactobacillus 1", "bacterium:genus:faecalibacterium 1", "bacterium:genus:anaerostipes 1",
                    "bacterium:genus:ruminococcus 1", "bacterium:genus:blautia 1", "bacterium:genus:bacteroides 1",
                ])
    }

    /// ごぼう 100 g → 食物繊維 5.7 g × 4 = 22.8 匹 → イヌリン (ビフィズス菌・乳酸菌・フィーカリバクテリウム・アナエロスティペス) と不溶性食物繊維 (ルミノコッカス・ブラウティア・バクテロイデス・乳酸菌) の重複を除いた 7 つに 3.257… 匹ずつ → 四捨五入で 3 匹。線の順に並ぶ。
    @Test func burdockShowsSevenBacteriaInLinkOrder() {
        let shown = displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:06084", grams: 100), master: master, tuning: tuning)
        #expect(shown.map(\.bacterium.name) == ["ビフィズス菌", "乳酸菌", "フィーカリバクテリウム", "アナエロスティペス", "ルミノコッカス", "ブラウティア", "バクテロイデス"])
        #expect(shown.map(\.count) == [3, 3, 3, 3, 3, 3, 3])
    }

    /// 納豆 45 g → 4.5 × 0.7 = 3.15 匹 → 生きた納豆菌 (納豆菌) とイソフラボン (エクオールをつくる菌) の 2 つに 1.575 匹ずつ → 2 匹ずつ。
    @Test func nattoShowsNattoBacteria() {
        let shown = displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:04046", grams: 45), master: master, tuning: tuning)
        #expect(shown.map(\.bacterium.name) == ["納豆菌", "エクオールをつくる菌"])
        #expect(shown.map(\.count) == [2, 2])
    }

    /// 端数の 0.5 は切り上げる。納豆 100 g → 10 × 0.7 = 7 匹 → 2 つの菌に 3.5 匹ずつ → 4 匹ずつ。
    @Test func halfCountRoundsUp() {
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:04046", grams: 100), master: master, tuning: tuning).map(\.count) == [4, 4])
    }

    /// 四捨五入で 0 匹になる菌は返さない (札にしない)。納豆 10 g → 0.7 匹 → 2 つの菌に 0.35 匹ずつ → 0 匹。
    /// 似ているが返す側: 納豆 20 g → 1.4 匹 → 0.7 匹ずつ → 1 匹ずつ。
    @Test func bacteriumRoundedToZeroIsNotShown() {
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:04046", grams: 10), master: master, tuning: tuning).isEmpty)
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:04046", grams: 20), master: master, tuning: tuning).map(\.count) == [1, 1])
    }

    /// 印の無い食材 (鶏むね肉)、菌が減る方向の線だけを持つ食材 (牛肉) と、同梱のデータに無い食材では菌を出さない (減る方向の線は集めた菌に数えない)。
    @Test func foodsThatCollectNothingShowNoBacteria() {
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:11219", grams: 100), master: master, tuning: tuning).isEmpty)
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:mext-8-2023:11051", grams: 100), master: master, tuning: tuning).isEmpty)
        #expect(displayedCollectedBacteria(meal: MealRecord(eatenDateTime: .now, foodID: "food:test:removed", grams: 100), master: master, tuning: tuning).isEmpty)
    }

    // MARK: - 食材の絞り込み

    /// 空の文字と空白だけの文字では絞り込まず、全部の食材を同じ順で返す。
    @Test func emptyQueryReturnsAllFoods() {
        #expect(matchingFoods(query: "", foods: master.foods).map(\.id) == master.foods.map(\.id))
        #expect(matchingFoods(query: "  ", foods: master.foods).map(\.id) == master.foods.map(\.id))
    }

    /// 名前の一部で絞り込み、同梱のデータの順 (1 品ずつ選んだ食材が先、成分表から作った食材は食品番号の順: 06295・06405)。成分表が調理の状態で分けた食品 (ごぼう 根 ゆで) は、ごぼうにまとまって出ない。
    @Test func queryMatchesPartOfName() {
        #expect(
            matchingFoods(query: "ごぼ", foods: master.foods).map(\.name)
                == ["ごぼう", "やまごぼう みそ漬", "堀川ごぼう"])
    }

    /// 空白 (半角・全角) で区切った語が全て名前に含まれる食材だけに当たる。語の順は問わない。
    @Test func queryWordsMustAllMatch() {
        let foods = [
            Food(id: "food:test:1", name: "じゃがいも 塊茎 皮なし 生", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false),
            Food(id: "food:test:2", name: "じゃがいも 塊茎 皮なし 蒸し", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false),
            Food(id: "food:test:3", name: "さつまいも 塊根 皮なし 生", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false),
        ]
        #expect(matchingFoods(query: "じゃがいも 生", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: "生\u{3000}じゃがいも", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: " 皮なし  ", foods: foods).map(\.id) == ["food:test:1", "food:test:2", "food:test:3"])
        #expect(matchingFoods(query: "じゃがいも 焼き", foods: foods).isEmpty)
    }

    /// まとめた食品の成分表の呼び名で検索しても、まとめた先の食材を選ぶ画面の食材が出る: 「薄力粉」で小麦粉、「赤ピーマン」でパプリカ (issue #169)。
    @Test func alternateNamesFindPickerFoods() {
        let pickerFoods = master.foods.filter(\.isPickable)
        #expect(matchingFoods(query: "薄力粉", foods: pickerFoods).map(\.name) == ["小麦粉"])
        #expect(matchingFoods(query: "赤ピーマン", foods: pickerFoods).map(\.name) == ["パプリカ"])
        #expect(matchingFoods(query: "九条ねぎ", foods: pickerFoods).map(\.name) == ["葉ねぎ"])
    }

    /// 空白で区切った語は、名前かほかの呼び名のどれか 1 つに全て含まれる時だけ当たる。名前とほかの呼び名にまたがって含まれても当たらない。
    @Test func queryWordsMustAllMatchOneOfTheNames() {
        let foods = [
            Food(id: "food:test:1", name: "小麦粉", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false, searchNames: ["薄力粉 1等", "強力粉 1等"]),
            Food(id: "food:test:2", name: "そば粉", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: false),
        ]
        #expect(matchingFoods(query: "強力粉", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: "薄力粉 1等", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: "粉", foods: foods).map(\.id) == ["food:test:1", "food:test:2"])
        #expect(matchingFoods(query: "小麦粉 薄力粉", foods: foods).isEmpty)
        #expect(matchingFoods(query: "薄力粉 強力粉", foods: foods).isEmpty)
    }

    /// ひらがなで入れてもカタカナの名前に当たる。
    @Test func hiraganaQueryMatchesKatakanaName() {
        #expect(matchingFoods(query: "よーぐると", foods: master.foods).map(\.name) == ["ヨーグルト"])
    }

    /// 当たる食材が無ければ空。
    @Test func unmatchedQueryReturnsNothing() {
        #expect(matchingFoods(query: "存在しない食材", foods: master.foods).isEmpty)
    }

    /// 全角と半角、大文字と小文字を区別しない。同梱のデータに英字の名前が無いため、英字の名前の食材を作って確かめる。
    @Test func queryIgnoresWidthAndCase() {
        let foods = [
            Food(id: "food:test:1", name: "Banana", fiberGramsPer100g: 1, role: nil, nutrientIDs: [], isCommon: true),
            Food(id: "food:test:2", name: "ヨーグルト", fiberGramsPer100g: 0, role: nil, nutrientIDs: [], isCommon: true),
        ]
        #expect(matchingFoods(query: "BANANA", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: "ｂａｎａｎａ", foods: foods).map(\.id) == ["food:test:1"])
        #expect(matchingFoods(query: "ﾖｰｸﾞﾙﾄ", foods: foods).map(\.id) == ["food:test:2"])
    }

    // MARK: - 入力の読み取り

    /// 量は 0 より大きい有限の数だけを受け付ける。前後の空白は無視する。
    @Test func parseGramsAcceptsOnlyPositiveFiniteNumbers() {
        #expect(parseGrams(text: "100") == 100)
        #expect(parseGrams(text: "0.5") == 0.5)
        #expect(parseGrams(text: "12,5") == 12.5)
        #expect(parseGrams(text: "1,2,3") == nil)
        #expect(parseGrams(text: "10000") == 10000)
        #expect(parseGrams(text: "10000.1") == nil)
        #expect(parseGrams(text: "1000000000000000000000") == nil)
        #expect(parseGrams(text: " 45 ") == 45)
        #expect(parseGrams(text: "0") == nil)
        #expect(parseGrams(text: "-1") == nil)
        #expect(parseGrams(text: "") == nil)
        #expect(parseGrams(text: "abc") == nil)
        #expect(parseGrams(text: "inf") == nil)
        #expect(parseGrams(text: "nan") == nil)
    }

    /// 量の入力は、空 (空白だけを含む) なら量の無い記録として保存でき、それ以外は `parseGrams(text:)` が読める数の時だけ保存できる。
    @Test func mealGramsInputIsSavableWhenBlankOrParsable() {
        #expect(isMealGramsInputSavable(text: ""))
        #expect(isMealGramsInputSavable(text: "   "))
        #expect(isMealGramsInputSavable(text: "100"))
        #expect(isMealGramsInputSavable(text: " 45 "))
        #expect(isMealGramsInputSavable(text: "10000"))
        #expect(!isMealGramsInputSavable(text: "10000.1"))
        #expect(!isMealGramsInputSavable(text: "0"))
        #expect(!isMealGramsInputSavable(text: "-1"))
        #expect(!isMealGramsInputSavable(text: "abc"))
        #expect(!isMealGramsInputSavable(text: " a "))
    }

    /// 歩いた時間は 1〜1440 の整数だけを受け付ける。
    @Test func parseMinutesAcceptsOneToADay() {
        #expect(parseMinutes(text: "1") == 1)
        #expect(parseMinutes(text: "30") == 30)
        #expect(parseMinutes(text: "1440") == 1440)
        #expect(parseMinutes(text: "1441") == nil)
        #expect(parseMinutes(text: "0") == nil)
        #expect(parseMinutes(text: "-5") == nil)
        #expect(parseMinutes(text: "1.5") == nil)
        #expect(parseMinutes(text: "") == nil)
    }

    /// 量を直す画面の保存は、まだ保存していない画面で、保存できる量の入力の時だけ受け付ける。一度保存した画面では、正しい量でも受け付けない (保存のボタンの 2 回押しで 2 回書き換えない)。
    @Test func canSaveMealOnlyOncePerSheet() {
        #expect(canSaveMeal(isSaved: false, gramsText: "100"))
        #expect(canSaveMeal(isSaved: false, gramsText: ""))
        #expect(!canSaveMeal(isSaved: false, gramsText: "abc"))
        #expect(!canSaveMeal(isSaved: true, gramsText: "100"))
        #expect(!canSaveMeal(isSaved: true, gramsText: ""))
    }

    /// 量の目安は、1 つ分の重さから廃棄率の分を除いた食べる部分の重さを整数の g に四捨五入して出す。廃棄率が 0 の食材には括弧の説明を付けない。
    @Test func amountGuideTextShowsEdibleGrams() {
        // ごぼう: 180 g × (100 - 10) % = 162 g
        #expect(amountGuideText(guide: FoodAmountGuide(unit: "1 本", grossGrams: 180, refusePercent: 10)) == "目安: 1 本で約 162 g (皮や根元など食べない部分を除いた重さ)")
        // にんじん: 135 g × 90 % = 121.5 g → 四捨五入で 122 g (端数の 0.5 を切り上げる境界)
        #expect(amountGuideText(guide: FoodAmountGuide(unit: "1 本", grossGrams: 135, refusePercent: 10)) == "目安: 1 本で約 122 g (皮や根元など食べない部分を除いた重さ)")
        // 木綿豆腐: 廃棄率 0 % では 1 つ分の重さのままで、括弧の説明を付けない
        #expect(amountGuideText(guide: FoodAmountGuide(unit: "1 丁", grossGrams: 300, refusePercent: 0)) == "目安: 1 丁で約 300 g")
    }

    /// 量を直す画面の入力欄は、量のある記録では保存した量を丸めずに表す文字、量の無い記録では空で始まる。
    /// 小数 2 桁の量 (12.34 g) と 0.1 g 未満の量 (0.04 g) も、何も変えずに保存すると同じ量に戻る (画面に出す `gramsText` の小数 1 桁に丸めると 12.3 g に変わり、0.04 g は "0.0" で保存できなくなる)。
    @Test func mealGramsInputTextStartsFromSavedGrams() {
        #expect(mealGramsInputText(grams: 100) == "100")
        #expect(mealGramsInputText(grams: 12.5) == "12.5")
        #expect(mealGramsInputText(grams: nil) == "")
        for grams in [12.34, 0.04, 100, 12.5] {
            #expect(parseGrams(text: mealGramsInputText(grams: grams)) == grams, "\(grams) g の入力欄を読み直すと同じ量にならない")
        }
    }

    /// 食材を選ぶ画面で押した食材は、印が無ければ最後に足され、付いていれば外れる。ほかの食材の印と順は変わらない。
    @Test func foodIDsAfterTapTogglesOnlyTappedFood() {
        #expect(foodIDsAfterTap(markedFoodIDs: [], tappedFoodID: "f1") == ["f1"])
        #expect(foodIDsAfterTap(markedFoodIDs: ["f2"], tappedFoodID: "f1") == ["f2", "f1"])
        #expect(foodIDsAfterTap(markedFoodIDs: ["f2", "f1", "f3"], tappedFoodID: "f1") == ["f2", "f3"])
        #expect(foodIDsAfterTap(markedFoodIDs: ["f1"], tappedFoodID: "f1") == [])
    }

    /// 活動の時間の保存は、まだ保存していない画面で、読める分の数の時だけその数を返す。一度保存した画面では、正しい分の数でも nil。
    @Test func activityMinutesToSaveOnlyOncePerSheet() {
        #expect(activityMinutesToSave(isSaved: false, text: "30") == 30)
        #expect(activityMinutesToSave(isSaved: false, text: "0") == nil)
        #expect(activityMinutesToSave(isSaved: true, text: "30") == nil)
        #expect(activityMinutesToSave(isSaved: true, text: "1440") == nil)
    }

    /// 量は整数なら小数を付けず、端数があれば小数 1 桁で出す。
    @Test func gramsTextDropsZeroDecimal() {
        #expect(gramsText(grams: 100) == "100")
        #expect(gramsText(grams: 12.5) == "12.5")
    }

    // MARK: - 記録の日時

    /// 今日を選んでいる時は今の時刻で入れる。
    @Test func todayUsesNow() {
        #expect(recordDateTime(selectedDay: date(year: 2026, month: 12, day: 5), now: date(year: 2026, month: 12, day: 5, hour: 7, minute: 40), calendar: calendar) == date(year: 2026, month: 12, day: 5, hour: 7, minute: 40))
    }

    /// ほかの日を選んでいる時は、その日の今と同じ時刻で入れる。
    @Test func otherDayUsesSameClockTime() {
        #expect(recordDateTime(selectedDay: date(year: 2026, month: 12, day: 3), now: date(year: 2026, month: 12, day: 5, hour: 7, minute: 40), calendar: calendar) == date(year: 2026, month: 12, day: 3, hour: 7, minute: 40))
    }

    /// 1 日はその日の 0 時以上、次の日の 0 時未満。
    @Test func dayIntervalIsMidnightToMidnight() {
        let interval = dayInterval(date: date(year: 2026, month: 12, day: 5, hour: 13), calendar: calendar)
        #expect(interval.start == date(year: 2026, month: 12, day: 5))
        #expect(interval.end == date(year: 2026, month: 12, day: 6))
    }

    // MARK: - 日付が変わった時

    /// 今日を選んでいた時は、日付が変わると新しい今日を選ぶ。
    @Test func todayFollowsDateChange() {
        #expect(selectedDayAfterDateChange(selectedDay: date(year: 2026, month: 12, day: 5), previousToday: date(year: 2026, month: 12, day: 5), today: date(year: 2026, month: 12, day: 6)) == date(year: 2026, month: 12, day: 6))
    }

    /// ほかの日を選んでいた時は、日付が変わってもその日のまま。日付が変わっていない時もそのまま。
    @Test func otherDayStaysOnDateChange() {
        #expect(selectedDayAfterDateChange(selectedDay: date(year: 2026, month: 12, day: 3), previousToday: date(year: 2026, month: 12, day: 5), today: date(year: 2026, month: 12, day: 6)) == date(year: 2026, month: 12, day: 3))
        #expect(selectedDayAfterDateChange(selectedDay: date(year: 2026, month: 12, day: 5), previousToday: date(year: 2026, month: 12, day: 5), today: date(year: 2026, month: 12, day: 5)) == date(year: 2026, month: 12, day: 5))
    }

    // MARK: - 実感の入力を作り直す値

    /// 保存済みの実感が無い時と有る時、同じ記録で値が 1 つ変わった時、別の記録の時に違う値になり、同じ記録と値なら同じ値になる。
    @Test func feelingFormIdentityChangesWithSavedFeeling() {
        let saved = FeelingRecord(feltDate: date(year: 2026, month: 12, day: 5), bellyLightness: 5, skinCondition: 3, mood: 4)
        let identity = feelingFormIdentity(savedFeeling: saved)
        #expect(feelingFormIdentity(savedFeeling: nil) != identity)
        #expect(feelingFormIdentity(savedFeeling: saved) == identity)
        saved.mood = 3
        #expect(feelingFormIdentity(savedFeeling: saved) != identity)
        #expect(feelingFormIdentity(savedFeeling: FeelingRecord(feltDate: date(year: 2026, month: 12, day: 5), bellyLightness: 5, skinCondition: 3, mood: 3)) != feelingFormIdentity(savedFeeling: saved))
    }

    // MARK: - 日を動かす

    /// 前の日・次の日へ動かし、今日までは動かせて、今日より先 (明日) には動かせない。
    @Test func movedSelectedDayStopsAtToday() {
        let now = date(year: 2026, month: 12, day: 5, hour: 9)
        #expect(movedSelectedDay(selectedDay: date(year: 2026, month: 12, day: 5), days: -1, now: now, calendar: calendar) == date(year: 2026, month: 12, day: 4))
        #expect(movedSelectedDay(selectedDay: date(year: 2026, month: 12, day: 4), days: 1, now: now, calendar: calendar) == date(year: 2026, month: 12, day: 5))
        #expect(movedSelectedDay(selectedDay: date(year: 2026, month: 12, day: 5), days: 1, now: now, calendar: calendar) == nil)
    }

    /// UTC の 0 時で選んだ昨日を、時間帯が東京に変わった後に次の日へ動かすと、今日 (東京の 0 時) に戻れる。
    @Test func movedSelectedDayReturnsToTodayAfterTimeZoneChange() {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        // 選んでいる日は UTC の 12 月 4 日 0 時 = 東京の 12 月 4 日 9 時
        #expect(movedSelectedDay(selectedDay: utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 4))!, days: 1, now: date(year: 2026, month: 12, day: 5, hour: 12), calendar: calendar) == date(year: 2026, month: 12, day: 5))
    }
}
