import Foundation
import Testing

@testable import Kingram

/// 調整値の読み込みのテスト。
struct TuningTests {
    /// テストごとに空の端末の設定を作る (アプリの端末の設定に触れないため)。
    private func makeEmptyDefaults() throws -> UserDefaults {
        let suiteName = "TuningTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// 上書きが無い時は、同梱の Tuning.json の既定値 (`documents/DIRECTION.md` の「調整値」の表の値) を返す。
    @Test func returnsBundledDefaultsWithoutOverrides() throws {
        let tuning = try loadTuning(defaults: makeEmptyDefaults())
        #expect(tuning.bacteriaPerFiberGram == 4)
        #expect(tuning.bacteriaPerTenGramsOfAddFood == 0.7)
        #expect(tuning.bacteriaPerTenGramsOfGrowFoodWithoutFiber == 0.7)
        #expect(tuning.bacteriaPerBacteriumOfMealWithoutGrams == 1)
        #expect(tuning.stoolDepartureRatio == 0.3)
        #expect(tuning.lookbackDaysBeforeStool == 3)
        #expect(tuning.drawnBacteriaLimit == 200)
        #expect(tuning.bacteriumScale == 1.0)
        #expect(tuning.wiggleSecondsLowerBound == 2.5)
        #expect(tuning.wiggleSecondsUpperBound == 6.5)
        #expect(tuning.gutPostsPerOpen == 12)
        #expect(tuning.widgetDrawnBacteriaLimit == 60)
        #expect(tuning.widgetBacteriumScale == 2.0)
        #expect(tuning.connectionDimmedNodeOpacity == 0.35)
        #expect(tuning.stoolRainEmojiCount == 100)
        #expect(tuning.stoolRainSeconds == 3.0)
    }

    /// 端末の設定に置いた上書きは、上書きしたプロパティだけを既定値に重ねる (テストは開発者メニューのある DEBUG ビルドで動く)。
    @Test func overridesReplaceOnlyTheGivenValues() throws {
        let defaults = try makeEmptyDefaults()
        defaults.set(["bacteriaPerFiberGram": 10.0, "drawnBacteriaLimit": 50], forKey: tuningOverridesDefaultsKey)
        let tuning = try loadTuning(defaults: defaults)
        #expect(tuning.bacteriaPerFiberGram == 10)
        #expect(tuning.drawnBacteriaLimit == 50)
        #expect(tuning.stoolDepartureRatio == 0.3)
    }

    /// 上書きの値の型が違う時は読み込みが投げ、読み直しは投げて今の調整値を変えない。
    @Test func brokenOverrideThrowsAndReloadKeepsTheCurrentValue() throws {
        let defaults = try makeEmptyDefaults()
        let store = try TuningStore(defaults: defaults)
        defaults.set(["stoolDepartureRatio": "多め"], forKey: tuningOverridesDefaultsKey)
        #expect(throws: DecodingError.self) { try loadTuning(defaults: defaults) }
        #expect(throws: DecodingError.self) { try store.reload() }
        #expect(store.tuning.stoolDepartureRatio == 0.3)
    }

    /// 起動時に上書きが壊れていると、上書きを消して同梱の既定値で始める (起動のたびに止まらない)。
    @Test func launchClearsBrokenOverrideAndUsesDefaults() throws {
        let defaults = try makeEmptyDefaults()
        defaults.set(["stoolDepartureRatio": "多め"], forKey: tuningOverridesDefaultsKey)
        #expect(try makeTuningStoreAtLaunch(defaults: defaults).tuning.stoolDepartureRatio == 0.3)
        #expect(defaults.dictionary(forKey: tuningOverridesDefaultsKey) == nil)
    }

    /// 上書きに JSON にできない値 (日時) がある時は、止まらずに投げ、起動時は上書きを消して同梱の既定値で始める。
    @Test func nonJSONOverrideThrowsAndLaunchClearsIt() throws {
        let defaults = try makeEmptyDefaults()
        defaults.set(["stoolDepartureRatio": Date()], forKey: tuningOverridesDefaultsKey)
        #expect(throws: TuningOverridesError.notJSONValue) { try loadTuning(defaults: defaults) }
        #expect(try makeTuningStoreAtLaunch(defaults: defaults).tuning.stoolDepartureRatio == 0.3)
        #expect(defaults.dictionary(forKey: tuningOverridesDefaultsKey) == nil)
    }

    /// 起動時に上書きが読める時は、上書きを残して使う。
    @Test func launchKeepsValidOverride() throws {
        let defaults = try makeEmptyDefaults()
        defaults.set(["stoolDepartureRatio": 0.5], forKey: tuningOverridesDefaultsKey)
        #expect(try makeTuningStoreAtLaunch(defaults: defaults).tuning.stoolDepartureRatio == 0.5)
        #expect(defaults.dictionary(forKey: tuningOverridesDefaultsKey) != nil)
    }

    /// 同梱に無い JSON ファイルを読もうとすると、ファイルが無いことを投げる。
    @Test func missingBundledJSONThrowsNotFound() {
        #expect(throws: BundledJSONError.self) { try loadBundledJSON(type: Master.self, resource: "NoSuchResource") }
    }

    /// 上書きを書いた後に読み直すと、アプリ全体が見る 1 つの値が変わる。
    @Test func storeReflectsOverridesAfterReload() throws {
        let defaults = try makeEmptyDefaults()
        let store = try TuningStore(defaults: defaults)
        #expect(store.tuning.stoolDepartureRatio == 0.3)
        defaults.set(["stoolDepartureRatio": 0.5], forKey: tuningOverridesDefaultsKey)
        try store.reload()
        #expect(store.tuning.stoolDepartureRatio == 0.5)
    }
}
