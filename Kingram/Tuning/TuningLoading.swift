import Foundation

/// 調整値の上書きを置く、端末の設定 (UserDefaults) のキー。値は Tuning のプロパティ名をキーにした辞書で、上書きする調整値だけを持つ。
/// 上書きを書くのは開発者メニューのあるビルド (`DEVELOPER_MENU`) の開発者メニュー。
let tuningOverridesDefaultsKey = "tuningOverrides"

/// 調整値の上書きを読めなかった理由。
enum TuningOverridesError: Error {
    /// 上書きに JSON にできない値 (日時・NaN・無限大など) がある
    case notJSONValue
}

/// 同梱の Tuning.json の既定値を読み、開発者メニューのあるビルド (`DEVELOPER_MENU`) では端末の設定に置かれた上書きを重ねた調整値を返す。
// defaults の既定値 sharedUserDefaults(): アプリと Widget が同じ上書きを読み、Widget も開発者メニューで変えた調整値で描くため
func loadTuning(bundle: Bundle = .main, defaults: UserDefaults = sharedUserDefaults()) throws -> Tuning {
    guard let url = bundle.url(forResource: "Tuning", withExtension: "json") else {
        throw BundledJSONError.notFound(resource: "Tuning")
    }
    let data = try Data(contentsOf: url)
    #if DEVELOPER_MENU
        if let overrides = defaults.dictionary(forKey: tuningOverridesDefaultsKey),
            var merged = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            merged.merge(overrides) { _, override in override }
            // JSON にできない値を JSONSerialization.data(withJSONObject:) に渡すと、Swift の error ではなく Objective-C の例外で止まり catch できないため、先に確かめて投げる
            guard JSONSerialization.isValidJSONObject(merged) else {
                throw TuningOverridesError.notJSONValue
            }
            return try JSONDecoder().decode(Tuning.self, from: JSONSerialization.data(withJSONObject: merged))
        }
    #endif
    return try JSONDecoder().decode(Tuning.self, from: data)
}
