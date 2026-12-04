import Foundation

/// アプリに同梱した JSON ファイルを読めなかった理由。
enum BundledJSONError: Error {
    /// バンドルに `<resource>.json` が無い
    case notFound(resource: String)
}

/// アプリに同梱した JSON ファイル (`<resource>.json`) を読んで型に起こす。
func loadBundledJSON<T: Decodable>(_ type: T.Type, resource: String, bundle: Bundle = .main) throws -> T {
    guard let url = bundle.url(forResource: resource, withExtension: "json") else {
        throw BundledJSONError.notFound(resource: resource)
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: Data(contentsOf: url))
}
