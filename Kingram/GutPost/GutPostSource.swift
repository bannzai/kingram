/// 腸内SNS の自分の腸の投稿を返すもの。投稿を作るモデルに頼む実装 (`DailyGutPostSource`) と、UI テストの差し替えがある。
protocol GutPostSource {
    /// 返す投稿が、返す時点までに受け取ったその日の投稿の全部か。true の時は、先に始めた受け取りが後から終わった時も、返した投稿が画面に出す並びになり得る
    /// (置き場所を先に読んだ受け取りは、後から足された投稿を含まないため、出すかは `GutSNSTimeline` が今出している投稿と比べて決める)。
    /// false の時は、その呼び出しで受け取った投稿だけを返す (前の投稿と入れ替える)
    var returnsAllPostsOfDay: Bool { get }

    /// 腸内SNS を開いた時に、記録の一部を投稿を作るモデルに送ることへの許可を聞く機能 (`AIConsentSheet(feature:)`)。聞かない時は nil
    var sendingConsentFeature: AIConsentFeature? { get }

    /// その日の記録 (`request`) をもとに、タイムラインに並べる投稿を新しい順に返す。
    /// `isPulled` は利用者が引っ張って更新した時に true、画面が出た時に false。投稿を作るモデルに頼む実装は、true の時だけ、記録が変わっていなくても投稿を足す (issue #105)
    func posts(request: GutPostRequest, isPulled: Bool) async throws -> [GutPost]
}

extension GutPostSource {
    /// false: 受け取った投稿を置いておかない実装 (UI テストの差し替え) は、その呼び出しの投稿だけを返すため
    var returnsAllPostsOfDay: Bool { false }

    /// nil: UI テストの差し替えは記録を外へ送らないため
    var sendingConsentFeature: AIConsentFeature? { nil }
}
