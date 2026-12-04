import Foundation

/// 腸内SNS の投稿 1 件。端末に保存しない (開くたびに変わるようにするため)。
struct GutPost: Codable, Identifiable {
    /// 投稿の ID の型
    typealias ID = UUID
    /// 投稿の ID
    var id: ID
    /// 投稿者
    var author: GutPostAuthor
    /// 本文。改行を含む
    var text: String
    /// 投稿した日時
    var postedDateTime: Date
    /// いいねの数
    var likes: Int
}
