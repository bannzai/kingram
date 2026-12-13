import Foundation

/// 自分の腸の投稿を作るモデル。選べるモデルの一覧は、この enum の case だけに置く。
/// 生の値は選んだモデルの保存 (`selectedGutPostModelUserDefaultsKey`) に書くため、変えない。
/// 開発者メニューのあるビルド (`DEVELOPER_MENU`。DEBUG ビルドと TestFlight の内部テスト用のビルド) だけで選べ、App Store で配るビルドはいつも `server` を使う (issue #98。App Store で配るビルドでどちらを使うかは owner が報告を見て決める)
nonisolated enum GutPostModel: String, CaseIterable, Identifiable {
    /// 自分のサーバー (`generateGutPosts`) を通して Claude に作ってもらう
    case server
    /// Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`) に端末から作ってもらう。
    /// 選ぶと、サーバーへ送っているのと同じ記録の一部 (`GutPostRequest`) が Apple のサーバーへ送られる
    case privateCloudCompute

    /// 開発者メニューの選択肢の ID
    var id: String { rawValue }

    /// 開発者メニューに出す名前
    var title: String {
        switch self {
        case .server: "サーバー (Claude)"
        case .privateCloudCompute: "Private Cloud Compute"
        }
    }
}

/// 選んだ投稿を作るモデル (`GutPostModel` の生の値) を保存する、UserDefaults のキー
let selectedGutPostModelUserDefaultsKey = "selectedGutPostModel"

/// 投稿を作るモデルとして選ばれているものを返す。`savedRawValue` は保存してある生の値 (無ければ nil)。
/// `hasDeveloperMenu` が false の時 (App Store で配るビルド) は、保存してある値を見ずに `server` を返す
/// (開発者メニューのあるビルドで Private Cloud Compute を選んだ端末に App Store で配るビルドを上書きで入れた時に、選び直す手段が無いまま Apple のサーバーへ送り続けないため)。
/// 何も選んでいない時と、保存してある値が今の一覧に無い時も `server` (選べるようにする前の動きを変えない側)
nonisolated func selectedGutPostModel(savedRawValue: String?, hasDeveloperMenu: Bool) -> GutPostModel {
    guard hasDeveloperMenu else { return .server }
    return savedRawValue.flatMap { GutPostModel(rawValue: $0) } ?? .server
}

/// このビルドに開発者メニュー (投稿を作るモデルを選ぶ唯一の場所) があるか
nonisolated var hasGutPostModelDeveloperMenu: Bool {
    #if DEVELOPER_MENU
        true
    #else
        false
    #endif
}
