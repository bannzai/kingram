import SwiftUI
import XCTest

@testable import Kingram

// テストのターゲットは既定で MainActor に隔離されるが、XCTestCase の init は隔離されていないため、型を nonisolated にしてテストの関数だけを MainActor にする
/// 7 日分の記録がある状態のふりかえりの画面を描き、画像をテスト結果に添付するテスト。
/// 開発者メニューの見本の記録は今日に合わせて日が変わるため、日と数を固定した記録で描くために、
/// 画面の中身 `ReviewWeekView` にテストが作った記録を渡して描く (アプリの画面は ReviewScreenTests が撮る)。CI が画像を artifact `screenshots` に取り出す。
nonisolated final class ReviewScreenshotTests: XCTestCase {
    /// 土曜から金曜の 7 日 (2026/11/28〜12/4) に、毎日の食べたものと、
    /// 4 日の歩いた記録・5 日のお通じ (最後の日は 2 回)・毎日の実感を入れて描いた画像を添付する。テストが確かめるのは描けたこと (画像の高さ) だけで、出す数と並びは ReviewCalculationTests が値で確かめ、見た目は添付した画像を目で見る。
    @MainActor
    func testRendersWeekWithRecords() throws {
        try renderAndAttachWeek(colorScheme: .light, attachmentName: "review-week-with-records")
    }

    /// 同じ 7 日の記録を、ダークモードの色で描いた画像を添付する。文字・背景を標準の色にし、お通じの日までの期間の列の塗りを標準の塗りにしたことを、
    /// ダークモードの画像で目で見て確かめるため (CI の UI テストの Simulator は `XCUIDevice.shared.appearance` を変えてもライトのまま撮れたため、画面の中身をここで描く)。
    @MainActor
    func testRendersWeekWithRecordsInDarkMode() throws {
        try renderAndAttachWeek(colorScheme: .dark, attachmentName: "review-week-with-records-dark")
    }

    /// 7 日の記録を `colorScheme` の色で描き、`attachmentName` の名前で画像をテスト結果に添付する。描けなかった時と画像が低すぎる時は失敗する
    @MainActor
    private func renderAndAttachWeek(colorScheme: ColorScheme, attachmentName: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        /// 日本時間の 2026 年 11 月 28 日 (土) から `dayIndex` 日後の `hour` 時。
        func dateTime(dayIndex: Int, hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: 28 + dayIndex, hour: hour))!
        }
        let renderer = ImageRenderer(
            content: ReviewWeekView(
                // 日ごとの食べたもの (食材の ID と量 g)。ごぼう・納豆・ごはん・オートミール・ブロッコリー・ヨーグルト
                meals: ([
                    [("food:mext-8-2023:06084", 100), ("food:mext-8-2023:01088", 150)],
                    [("food:mext-8-2023:01088", 300)],
                    [("food:mext-8-2023:01004", 50), ("food:mext-8-2023:06263", 120), ("food:mext-8-2023:13025", 100)],
                    [("food:mext-8-2023:06084", 120), ("food:mext-8-2023:04046", 45), ("food:mext-8-2023:01088", 150)],
                    [("food:mext-8-2023:04046", 45), ("food:mext-8-2023:01088", 150)],
                    [("food:mext-8-2023:06084", 150), ("food:mext-8-2023:01004", 50), ("food:mext-8-2023:04046", 45)],
                    [("food:mext-8-2023:06263", 100), ("food:mext-8-2023:01004", 40), ("food:mext-8-2023:13025", 100)],
                ] as [[(Food.ID, Double)]]).enumerated().flatMap { dayIndex, dayMeals in
                    dayMeals.enumerated().map { mealIndex, meal in
                        // 8 時・13 時・18 時に食べた記録にする
                        MealRecord(eatenDateTime: dateTime(dayIndex: dayIndex, hour: 8 + mealIndex * 5), foodID: meal.0, grams: meal.1)
                    }
                },
                walks: [(0, 30), (3, 45), (5, 20), (6, 15)].map { WalkRecord(walkedDateTime: dateTime(dayIndex: $0.0, hour: 18), minutes: $0.1) },
                stools: [(0, StoolForm.hard), (2, .banana), (3, .banana), (5, .soft), (6, .banana), (6, .pellets)].enumerated().map { index, stool in
                    // 7 時と 21 時に交互に置き、最後の日の 2 回を朝と夜に分ける
                    StoolRecord(passedDateTime: dateTime(dayIndex: stool.0, hour: 7 + index % 2 * 14), form: stool.1)
                },
                feelings: [(3, 3, 3), (2, 3, 2), (3, 3, 4), (4, 3, 4), (2, 2, 3), (4, 4, 4), (5, 4, 5)].enumerated().map { dayIndex, values in
                    FeelingRecord(feltDate: feltDate(dateTime: dateTime(dayIndex: dayIndex, hour: 12), timeZone: calendar.timeZone), bellyLightness: values.0, skinCondition: values.1, mood: values.2)
                },
                master: try loadBundledJSON(type: Master.self, resource: "Master"),
                tuning: try loadTuning(defaults: UserDefaults(suiteName: "ReviewScreenshotTests")!),
                today: dateTime(dayIndex: 6, hour: 21),
                calendar: calendar
            )
            // 402pt: CI の UI テストが使う iPhone 17 の画面の幅
            .frame(width: 402)
            .background(Color(.systemGroupedBackground))
            .environment(\.colorScheme, colorScheme)
        )
        // 3: iPhone 17 の画面の倍率
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage, "画面を描けない")
        XCTAssertGreaterThan(image.size.height, 400, "7 日の表とまとめが描かれていない")

        let attachment = XCTAttachment(image: image)
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
