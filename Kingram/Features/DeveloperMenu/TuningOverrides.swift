#if DEBUG
    import Foundation

    /// 開発者メニューで変えられる調整値 1 つ。`Tuning` のプロパティごとに 1 つある。
    struct TuningField: Identifiable {
        /// 数の種類ごとの、値の場所・1 回押した時に変わる量・選べる範囲
        enum Kind {
            /// 小数の調整値。範囲は今の調整値から決める (下限と上限の組の調整値で、下限が上限を超えないようにするため)
            case double(WritableKeyPath<Tuning, Double>, step: Double, range: (Tuning) -> ClosedRange<Double>)
            /// 整数の調整値
            case int(WritableKeyPath<Tuning, Int>, step: Int, range: (Tuning) -> ClosedRange<Int>)
        }

        /// `Tuning` のプロパティ名。操作要素の identifier (`developer_menu_tuning_<id>`) にも使う
        let id: String
        /// 開発者メニューに出す名前 (`documents/DIRECTION.md` の「調整値」の表の言葉)
        let title: String
        /// 値の場所と変え方
        let kind: Kind
    }

    /// 開発者メニューに並べる調整値。`Tuning` の全てのプロパティを持つ (足し忘れはテストが見つける)。
    /// 1 回押した時に変わる量と範囲は、見た目と手触りを確かめるために動かす幅で、調整値そのものではない。
    let tuningFields: [TuningField] = [
        TuningField(id: "bacteriaPerFiberGram", title: "食物繊維 1 g あたりに集まる菌の数 (匹)", kind: .double(\.bacteriaPerFiberGram, step: 0.5, range: { _ in 0...20 })),
        TuningField(id: "bacteriaPerTenGramsOfAddFood", title: "補菌の食材 10 g あたりに集まる菌の数 (匹)", kind: .double(\.bacteriaPerTenGramsOfAddFood, step: 0.1, range: { _ in 0...10 })),
        TuningField(id: "stoolDepartureRatio", title: "お通じ 1 回で旅立つ菌の割合 (0〜1)", kind: .double(\.stoolDepartureRatio, step: 0.05, range: { _ in 0...1 })),
        TuningField(id: "lookbackDaysBeforeStool", title: "ふりかえりで、お通じの日からさかのぼる日数", kind: .int(\.lookbackDaysBeforeStool, step: 1, range: { _ in 1...7 })),
        TuningField(id: "drawnBacteriaLimit", title: "腸の中に描く菌の数の上限 (匹)", kind: .int(\.drawnBacteriaLimit, step: 10, range: { _ in 10...1000 })),
        TuningField(id: "bacteriumScale", title: "菌の大きさ (倍)", kind: .double(\.bacteriumScale, step: 0.1, range: { _ in 0.1...3 })),
        TuningField(id: "wiggleSecondsLowerBound", title: "菌が 1 往復する秒数の下限", kind: .double(\.wiggleSecondsLowerBound, step: 0.5, range: { 0.5...$0.wiggleSecondsUpperBound })),
        TuningField(id: "wiggleSecondsUpperBound", title: "菌が 1 往復する秒数の上限", kind: .double(\.wiggleSecondsUpperBound, step: 0.5, range: { $0.wiggleSecondsLowerBound...30 })),
        TuningField(id: "gutPostsPerOpen", title: "腸内SNS を開いた時に並べる見本の投稿の数", kind: .int(\.gutPostsPerOpen, step: 1, range: { _ in 1...50 })),
    ]

    /// 調整値を、プロパティ名をキーにした辞書にする (端末の設定に置ける形)。
    func tuningDictionary(_ tuning: Tuning) throws -> [String: Any] {
        guard let dictionary = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tuning)) as? [String: Any] else {
            // Tuning は struct で、JSON にすると必ずオブジェクトになる。ならない時は作りの誤り
            preconditionFailure("調整値を JSON のオブジェクトにできない")
        }
        return dictionary
    }

    /// 開発者メニューで変えた調整値を、端末の設定に上書きとして書く。同梱の既定値と違う調整値だけを書き、全部が既定値と同じなら上書きを消す。
    /// 同じ調整値で何回書いても、端末の設定は同じになる。
    func writeTuningOverrides(_ tuning: Tuning, bundle: Bundle = .main, defaults: UserDefaults = .standard) throws {
        let bundled = try tuningDictionary(loadBundledJSON(Tuning.self, resource: "Tuning", bundle: bundle))
        let overrides = try tuningDictionary(tuning).filter { key, value in
            (bundled[key] as? NSObject) != (value as? NSObject)
        }
        if overrides.isEmpty {
            removeTuningOverrides(defaults: defaults)
        } else {
            defaults.set(overrides, forKey: tuningOverridesDefaultsKey)
        }
    }

    /// 端末の設定の上書きを消し、調整値を同梱の既定値に戻す。
    func removeTuningOverrides(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: tuningOverridesDefaultsKey)
    }
#endif
