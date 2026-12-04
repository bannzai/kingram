import Foundation

/// 調整値の上書きを置く、端末の設定 (UserDefaults) のキー。値は Tuning のプロパティ名をキーにした辞書で、上書きする調整値だけを持つ。
/// 上書きを書くのは DEBUG ビルドの開発者メニュー。
let tuningOverridesDefaultsKey = "tuningOverrides"

/// 同梱の Tuning.json の既定値を読み、DEBUG ビルドでは端末の設定に置かれた上書きを重ねた調整値を返す。
func loadTuning(bundle: Bundle = .main, defaults: UserDefaults = .standard) throws -> Tuning {
    guard let url = bundle.url(forResource: "Tuning", withExtension: "json") else {
        throw BundledJSONError.notFound(resource: "Tuning")
    }
    let data = try Data(contentsOf: url)
    #if DEBUG
        if let overrides = defaults.dictionary(forKey: tuningOverridesDefaultsKey),
            var merged = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            merged.merge(overrides) { _, override in override }
            return try JSONDecoder().decode(Tuning.self, from: JSONSerialization.data(withJSONObject: merged))
        }
    #endif
    return try JSONDecoder().decode(Tuning.self, from: data)
}
