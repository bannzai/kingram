/// 腸内SNS の投稿者 (菌のアカウント)。
struct GutPostAuthor: Codable {
    /// 例: ビフィズス菌@宿主の大腸在住
    var name: String
    /// @ の後ろ
    var handle: String
    /// 菌ではないアカウント (腸内ニュース速報など) は nil
    var bacteriumID: Bacterium.ID?
}
