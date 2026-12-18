import Foundation

/// 自分の腸の投稿を作るモデル。選べるモデルの一覧は、この enum の case だけに置く。
/// 生の値は選んだモデルの保存 (`selectedGutPostModelUserDefaultsKey`) に書くため、変えない。
/// App Store で配るビルドは Private Cloud Compute だけを使い、Claude の道 (`server`) はコンパイル条件 `DEVELOPER_MENU` のあるビルド
/// (DEBUG ビルドと TestFlight の内部テスト用のビルド) にだけ入る (owner の決定「Claude を一切使わない版にしてから出す」。issue #147)
nonisolated enum GutPostModel: String, CaseIterable, Identifiable {
    /// Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`) に端末から作ってもらう。
    /// その日の記録の一部 (`GutPostRequest`) が Apple のサーバーへ送られる
    case privateCloudCompute
    #if DEVELOPER_MENU
        /// 自分のサーバー (`generateGutPosts`) を通して Claude に作ってもらう。開発者メニューで選んだ時だけ使う (TestFlight に配ったビルドと読み比べるため)
        case server
    #endif

    /// 開発者メニューの選択肢の ID
    var id: String { rawValue }

    /// 開発者メニューに出す名前
    var title: String {
        switch self {
        case .privateCloudCompute: "Private Cloud Compute"
        #if DEVELOPER_MENU
            case .server: "サーバー (Claude)"
        #endif
        }
    }
}

/// 選んだ投稿を作るモデル (`GutPostModel` の生の値) を保存する、UserDefaults のキー
let selectedGutPostModelUserDefaultsKey = "selectedGutPostModel"

/// 投稿を作るモデルとして選ばれているものを返す。`savedRawValue` は保存してある生の値 (無ければ nil)。
/// `hasDeveloperMenu` が false の時 (App Store で配るビルド) は、保存してある値を見ずに `privateCloudCompute` を返す
/// (開発者メニューのあるビルドで Claude の道を選んだ端末に App Store で配るビルドを上書きで入れた時も、Claude の道を呼ばないため)。
/// 何も選んでいない時と、保存してある値が今の一覧に無い時も `privateCloudCompute` (App Store で配るビルドと同じ道)
nonisolated func selectedGutPostModel(savedRawValue: String?, hasDeveloperMenu: Bool) -> GutPostModel {
    guard hasDeveloperMenu else { return .privateCloudCompute }
    return savedRawValue.flatMap { GutPostModel(rawValue: $0) } ?? .privateCloudCompute
}

/// このビルドに開発者メニュー (投稿を作るモデルを選ぶ唯一の場所) があるか
nonisolated var hasGutPostModelDeveloperMenu: Bool {
    #if DEVELOPER_MENU
        true
    #else
        false
    #endif
}
