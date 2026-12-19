/// うんちの形。記録の画面の 5 つの選択肢。
/// 保存した記録が rawValue を持つため、rawValue は一度配った後に変えない。うんちの知らせの形 (`functions/src/public_gut.ts` の STOOL_FORMS) も同じ rawValue で送る。
/// サーバーの答えを読む nonisolated の decoder (`FollowingFeed.StoolNotice`) からも作るため nonisolated にする
nonisolated enum StoolForm: String, Codable, CaseIterable {
    /// コロコロ
    case pellets
    /// かたい
    case hard
    /// バナナ
    case banana
    /// やわらか
    case soft
    /// 水っぽい
    case watery
}
