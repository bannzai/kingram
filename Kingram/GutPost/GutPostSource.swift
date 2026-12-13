/// 腸内SNS の自分の腸の投稿を返すもの。サーバーの AI に頼む実装 (`ServerGutPostSource`) と、UI テストの差し替えがある。
protocol GutPostSource {
    /// その日の記録 (`request`) をもとに、タイムラインに並べる投稿を新しい順に返す。
    /// `isPulled` は利用者が引っ張って更新した時に true、画面が出た時に false。サーバーに頼む実装は、true の時だけ、記録が変わっていなくても投稿を足す (issue #105)
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost]
}
