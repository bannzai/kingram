import SwiftUI
import WidgetKit
import XCTest

@testable import Kingram

// テストのターゲットは既定で MainActor に隔離されるが、XCTestCase の init は隔離されていないため、型を nonisolated にしてテストの関数だけを MainActor にする
/// Widget の中身 (`KingramWidgetContentView`) を小と中の大きさで描き、画像をテスト結果に添付するテスト。CI が画像を artifact `screenshots` に取り出す。
/// ホーム画面に置いた Widget そのものはテストから描けないため、Widget と同じ中身の View に、Widget と同じ大きさと余白を付けて描く。
nonisolated final class KingramWidgetScreenshotTests: XCTestCase {
    /// 今日のごぼう・納豆・ヨーグルト・ごはんの記録で、小の Widget を描く。
    @MainActor
    func testRendersSmallWithRecords() throws {
        try renderAndAttach(entry: entryWithRecords(), family: .systemSmall, attachmentName: "widget-small-with-records")
    }

    /// 同じ記録で、中の Widget を描く。
    @MainActor
    func testRendersMediumWithRecords() throws {
        try renderAndAttach(entry: entryWithRecords(), family: .systemMedium, attachmentName: "widget-medium-with-records")
    }

    /// 今日の記録が無い時の小の Widget を描く。菌のいない腸と、記録をうながす文 (`noMealMessage`) を出す中身であることを確かめてから描く。
    @MainActor
    func testRendersSmallWithoutRecords() throws {
        let entry = try entry(meals: [])
        XCTAssertTrue(entry.drawnBacteria.isEmpty, "記録が無いのに腸に菌を描く")
        XCTAssertEqual(kingramWidgetMessage(entry: entry), noMealMessage, "記録をうながす文を出さない")
        try renderAndAttach(entry: entry, family: .systemSmall, attachmentName: "widget-small-without-records")
    }

    /// 今日の記録が無い時の中の Widget を描く。
    @MainActor
    func testRendersMediumWithoutRecords() throws {
        let entry = try entry(meals: [])
        XCTAssertTrue(entry.drawnBacteria.isEmpty, "記録が無いのに腸に菌を描く")
        XCTAssertEqual(kingramWidgetMessage(entry: entry), noMealMessage, "記録をうながす文を出さない")
        try renderAndAttach(entry: entry, family: .systemMedium, attachmentName: "widget-medium-without-records")
    }

    /// 日本時間の 2026-12-05 21 時
    private var now: Date { Date(timeIntervalSince1970: 1_796_472_000) }

    /// 日本時間で日を区切る暦
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    /// 今日 (日本時間の 2026-12-05) の朝昼晩に食べた記録で求めた中身
    @MainActor
    private func entryWithRecords() throws -> KingramWidgetEntry {
        // 食材の ID と量 g と食べた時 (`now` の何時間前)。ごぼう・納豆・ヨーグルト・ごはん・ブロッコリー
        try entry(
            meals: [
                ("food:mext-8-2023:06084", 150, 13), ("food:mext-8-2023:04046", 45, 13), ("food:mext-8-2023:13025", 100, 8),
                ("food:mext-8-2023:01088", 300, 8), ("food:mext-8-2023:06263", 120, 2),
            ].map { MealRecord(eatenDateTime: now.addingTimeInterval(-Double($0.2) * 60 * 60), foodID: $0.0, grams: Double($0.1)) })
    }

    /// `meals` から、同梱のデータと同梱の調整値で求めた中身を返す
    @MainActor
    private func entry(meals: [MealRecord]) throws -> KingramWidgetEntry {
        kingramWidgetEntry(
            date: now, meals: meals, stools: [], calendar: calendar,
            master: try loadBundledJSON(type: Master.self, resource: "Master"),
            tuning: try loadTuning(defaults: UserDefaults(suiteName: "KingramWidgetScreenshotTests")!)
        )
    }

    /// `entry` を `family` の大きさで描き、`attachmentName` の名前で画像をテスト結果に添付する。描けなかった時は失敗する
    @MainActor
    private func renderAndAttach(entry: KingramWidgetEntry, family: WidgetFamily, attachmentName: String) throws {
        // 170pt 四方と 364×170pt: 幅 402pt の iPhone (CI の UI テストが使う iPhone 17) の小と中の Widget の大きさ (Human Interface Guidelines の Widgets の大きさの表)
        let size = family == .systemMedium ? CGSize(width: 364, height: 170) : CGSize(width: 170, height: 170)
        let renderer = ImageRenderer(
            content: KingramWidgetContentView(entry: entry, family: family)
                // 16pt: ホーム画面の Widget の中身に WidgetKit が付ける既定の余白
                .padding(16)
                .frame(width: size.width, height: size.height)
                .background(Color(.systemBackground))
                // 22pt: ホーム画面の Widget の角の丸み
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .padding(8)
                .background(Color(.systemGray5))
        )
        // 3: iPhone 17 の画面の倍率
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage, "Widget の中身を描けない")
        XCTAssertEqual(image.size.width, size.width + 16, accuracy: 1)

        let attachment = XCTAttachment(image: image)
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
