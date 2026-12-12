import Foundation

/// Widget が中身を読んで描くまでの経過を、開発者メニューのあるビルド (`DEVELOPER_MENU`) だけで置く共有の端末の設定のキー。
/// Widget は別のプロセスで動き、リモートの Simulator からはログを読めないため、開発者メニューで経過を見て止まった所を確かめる
let kingramWidgetDiagnosticsDefaultsKey = "kingramWidgetDiagnostics"

/// 経過を何件まで残すか。1 回の描き直しで 3〜4 件書くため、直近の数回分を見られる数
let kingramWidgetDiagnosticsLimit = 20

/// 開発者メニューのあるビルド (`DEVELOPER_MENU`) だけで、Widget の経過を 1 件 (`step`) 時刻を付けて共有の端末の設定に足す。古いものから消し、`kingramWidgetDiagnosticsLimit` 件までにする。
/// App Store 配布のビルドでは何もしない
// defaults の既定値 sharedUserDefaults(): アプリの開発者メニューが Widget の書いた経過を読めるようにするため (テストは専用の UserDefaults を渡す)
func recordKingramWidgetDiagnostic(step: String, now: Date = .now, defaults: UserDefaults = sharedUserDefaults()) {
    #if DEVELOPER_MENU
        defaults.set(
            Array(
                (kingramWidgetDiagnostics(defaults: defaults) + ["\(now.formatted(.iso8601.time(includingFractionalSeconds: false))) \(step)"])
                    .suffix(kingramWidgetDiagnosticsLimit)),
            forKey: kingramWidgetDiagnosticsDefaultsKey)
    #endif
}

/// Widget が書いた経過を古い順に返す。何も書かれていない時は空
// defaults の既定値 sharedUserDefaults(): recordKingramWidgetDiagnostic の書き先と同じにするため
func kingramWidgetDiagnostics(defaults: UserDefaults = sharedUserDefaults()) -> [String] {
    defaults.stringArray(forKey: kingramWidgetDiagnosticsDefaultsKey) ?? []
}
