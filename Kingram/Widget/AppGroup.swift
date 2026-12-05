import Foundation

/// アプリと Widget が共有する保存の場所 (App Group) の名前。アプリの bundle ID `app.bannzai.kingram` に合わせた。
/// `Kingram/Kingram.entitlements` と `KingramWidget/KingramWidget.entitlements` の App Group と同じ値にする。
let appGroupIdentifier = "group.app.bannzai.kingram"

/// アプリと Widget が共有する端末の設定。調整値の上書きを置き、Widget も開発者メニューで変えた調整値で描く。
/// 共有の設定を開けない時 (名前が使えない時) は、アプリだけの端末の設定を返す。
func sharedUserDefaults() -> UserDefaults {
    UserDefaults(suiteName: appGroupIdentifier) ?? .standard
}
