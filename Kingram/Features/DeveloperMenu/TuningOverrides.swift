#if DEVELOPER_MENU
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
    /// 1 回押した時に変わる量と範囲は、見た目と手触りを確かめるために動かす幅で、調整値そのものではない。範囲は既定値 (Tuning.json) を含み、行ごとのコメントに選んだ理由を書く。
    let tuningFields: [TuningField] = [
        // 0.5 刻み・0〜20: 既定値の 0 倍 (集まらない) から約 5 倍までを、1 日分の食物繊維 (20 g 前後) で数百匹の差が出る幅で動かせるように
        TuningField(id: "bacteriaPerFiberGram", title: "食物繊維 1 g あたりに集まる菌の数 (匹)", kind: .double(\.bacteriaPerFiberGram, step: 0.5, range: { _ in 0...20 })),
        // 0.1 刻み・0〜10: 既定値を小数第 1 位 (既定値の書き方の桁) で動かせ、上は食物繊維 1 g あたりと同じ桁 (補菌が育菌より多く集まる見え方) まで試せるように
        TuningField(id: "bacteriaPerTenGramsOfAddFood", title: "補菌の食材 10 g あたりに集まる菌の数 (匹)", kind: .double(\.bacteriaPerTenGramsOfAddFood, step: 0.1, range: { _ in 0...10 })),
        // 0.1 刻み・0〜10: 補菌の食材 10 g あたりと同じ数え方 (食べた量で決める) のため、同じ刻みと範囲にした
        TuningField(id: "bacteriaPerTenGramsOfGrowFoodWithoutFiber", title: "食物繊維の無い育菌の食材 (魚) 10 g あたりに集まる菌の数 (匹)", kind: .double(\.bacteriaPerTenGramsOfGrowFoodWithoutFiber, step: 0.1, range: { _ in 0...10 })),
        // 0.5 刻み・0〜10: 既定値 (1 匹) を 0 (集まらない) から、量を入れた食べたもの 1 件で 1 つの菌に届く数 (ごぼう 100 g で約 3.3 匹) を超える 10 匹まで動かせるように
        TuningField(id: "bacteriaPerBacteriumOfMealWithoutGrams", title: "量を入れずに記録した食べたもの 1 件で、関わる菌 1 種類ごとに集まる菌の数 (匹)", kind: .double(\.bacteriaPerBacteriumOfMealWithoutGrams, step: 0.5, range: { _ in 0...10 })),
        // 0.05 刻み・0〜1: 割合として取りうる値の全体。5% 刻みは旅立つ数の違いが画面で見分けられる最小の幅として選んだ
        TuningField(id: "stoolDepartureRatio", title: "うんち 1 回で旅立つ菌の割合 (0〜1)", kind: .double(\.stoolDepartureRatio, step: 0.05, range: { _ in 0...1 })),
        // 1 日刻み・1〜7: 見本の記録とふりかえりが扱う期間が 1 週間のため
        TuningField(id: "lookbackDaysBeforeStool", title: "ふりかえりで、うんちの日からさかのぼる日数", kind: .int(\.lookbackDaysBeforeStool, step: 1, range: { _ in 1...7 })),
        // 10 匹刻み・10〜1000: 既定値の約 1/20 から約 5 倍まで。描画の重さを確かめる上限として 1000 にした
        TuningField(id: "drawnBacteriaLimit", title: "腸の中に描く菌の数の上限 (匹)", kind: .int(\.drawnBacteriaLimit, step: 10, range: { _ in 10...1000 })),
        // 0.1 倍刻み・0.1〜3 倍: 0 倍は菌が見えなくなるため下限を 0.1、腸の形からはみ出さない見込みの大きさとして上限を 3 倍にした
        TuningField(id: "bacteriumScale", title: "菌の大きさ (倍)", kind: .double(\.bacteriumScale, step: 0.1, range: { _ in 0.1...3 })),
        // 0.5 秒刻み・0.5 秒〜上限: 0 秒は動きにならないため 0.5 秒から。上限を超えると範囲が逆になるため今の上限まで
        TuningField(id: "wiggleSecondsLowerBound", title: "菌が 1 往復する秒数の下限", kind: .double(\.wiggleSecondsLowerBound, step: 0.5, range: { 0.5...$0.wiggleSecondsUpperBound })),
        // 0.5 秒刻み・下限〜30 秒: 既定値の約 5 倍で、止まって見えるほど遅い動きまで試せるように
        TuningField(id: "wiggleSecondsUpperBound", title: "菌が 1 往復する秒数の上限", kind: .double(\.wiggleSecondsUpperBound, step: 0.5, range: { $0.wiggleSecondsLowerBound...30 })),
        // 1 件刻み・1〜50: 既定値の約 4 倍で、投稿が多い一覧のスクロールを試せるように
        TuningField(id: "gutPostsPerOpen", title: "腸内SNS を開いた時に並べる見本の投稿の数", kind: .int(\.gutPostsPerOpen, step: 1, range: { _ in 1...50 })),
        // 10 匹刻み・10〜300: 既定値の 1/6 から 5 倍まで。小の Widget (約 170pt 四方) の腸に菌が重なって色の見分けが付かなくなる数まで試せるように
        TuningField(id: "widgetDrawnBacteriaLimit", title: "Widget の腸の中に描く菌の数の上限 (匹)", kind: .int(\.widgetDrawnBacteriaLimit, step: 10, range: { _ in 10...300 })),
        // 0.1 倍刻み・0.5〜5 倍: Widget は腸を菌の画面の半分ほどに縮めて描くため、菌の画面の範囲 (0.1〜3 倍) より大きい側へ寄せた
        TuningField(id: "widgetBacteriumScale", title: "Widget の菌の大きさ (倍)", kind: .double(\.widgetBacteriumScale, step: 0.1, range: { _ in 0.5...5 })),
        // 0.05 刻み・0.05〜1: 0 は要素が見えず押せると分からなくなるため 0.05 から。1 は光っている要素と同じ濃さで、見分けが付かない状態 (owner の指摘 issue #90 の前) まで試せるように
        TuningField(id: "connectionDimmedNodeOpacity", title: "つながりの画面の光っていない要素の不透明度 (0〜1)", kind: .double(\.connectionDimmedNodeOpacity, step: 0.05, range: { _ in 0.05...1 })),
        // 10 個刻み・0〜500: 0 は降らない時の見え方、上は既定値の 5 倍で、描画が重くならないかを確かめられる数まで
        TuningField(id: "stoolRainEmojiCount", title: "うんちの絵文字の雨で降らせる絵文字の数 (個)", kind: .int(\.stoolRainEmojiCount, step: 10, range: { _ in 0...500 })),
        // 0.5 秒刻み・1〜10 秒: 1 秒より短いと絵文字が見分けられず、10 秒より長いと画面の操作の邪魔に見える長さまで試せるように
        TuningField(id: "stoolRainSeconds", title: "うんちの絵文字の雨が降る秒数", kind: .double(\.stoolRainSeconds, step: 0.5, range: { _ in 1...10 })),
    ]

    /// 調整値を、プロパティ名をキーにした辞書にする (端末の設定に置ける形)。
    func tuningDictionary(tuning: Tuning) throws -> [String: Any] {
        guard let dictionary = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tuning)) as? [String: Any] else {
            // Tuning は struct で、JSON にすると必ずオブジェクトになる。ならない時は作りの誤り
            preconditionFailure("調整値を JSON のオブジェクトにできない")
        }
        return dictionary
    }

    /// 開発者メニューで変えた調整値を、端末の設定に上書きとして書く。同梱の既定値と違う調整値だけを書き、全部が既定値と同じなら上書きを消す。
    /// 同じ調整値で何回書いても、端末の設定は同じになる。
    // bundle の既定値 .main と defaults の既定値 sharedUserDefaults(): アプリが起動時に読む同梱の Tuning.json と上書きの置き場 (loadTuning の既定) と同じにするため (テストは専用の UserDefaults を渡す)
    func writeTuningOverrides(tuning: Tuning, bundle: Bundle = .main, defaults: UserDefaults = sharedUserDefaults()) throws {
        // 同梱の既定値は filter のクロージャの外で 1 回だけ読む (畳むと調整値の項目ごとに同梱のファイルを読み直すため)
        let bundled = try tuningDictionary(tuning: loadBundledJSON(type: Tuning.self, resource: "Tuning", bundle: bundle))
        let overrides = try tuningDictionary(tuning: tuning).filter { key, value in
            (bundled[key] as? NSObject) != (value as? NSObject)
        }
        if overrides.isEmpty {
            removeTuningOverrides(defaults: defaults)
        } else {
            defaults.set(overrides, forKey: tuningOverridesDefaultsKey)
        }
    }

    /// 端末の設定の上書きを消し、調整値を同梱の既定値に戻す。
    // defaults の既定値 sharedUserDefaults(): 上書きの置き場 (loadTuning の既定) と同じにするため
    func removeTuningOverrides(defaults: UserDefaults = sharedUserDefaults()) {
        defaults.removeObject(forKey: tuningOverridesDefaultsKey)
    }
#endif
