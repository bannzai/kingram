/// 腸内SNS の投稿を返すもの。同梱の見本を返す実装 (`SampleGutPostSource`) と、後で足すサーバーに頼む実装がある。
protocol GutPostSource {
    /// タイムラインに並べる投稿を、新しい順に返す。
    func posts() async throws -> [GutPost]
}
