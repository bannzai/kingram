/// 腸内SNS の自分の腸の投稿を返すもの。サーバーの AI に頼む実装 (`ServerGutPostSource`) と、UI テストの差し替えがある。
protocol GutPostSource {
    /// その日の記録 (`request`) をもとに、タイムラインに並べる投稿を新しい順に返す。
    func posts(request: GutPostRequest) async throws -> [GutPost]
}
