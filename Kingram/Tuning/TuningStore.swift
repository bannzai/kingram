import Foundation
import Observation

/// アプリ全体が見る 1 つの調整値。アプリの入口で 1 つだけ作り、environment で全画面に渡す。
/// 開発者メニューで上書きを書いた後に `reload()` を呼ぶと、アプリを作り直さずに全画面に反映される。
@Observable final class TuningStore {
    /// 今の調整値。同梱の既定値に、開発者メニューのあるビルド (`DEVELOPER_MENU`) では端末の設定の上書きを重ねたもの
    private(set) var tuning: Tuning
    /// 既定値の Tuning.json を読むバンドル
    private let bundle: Bundle
    /// 上書きを読む端末の設定
    private let defaults: UserDefaults

    /// 調整値を読んで作る。同梱の Tuning.json が無い・読めない時は投げる
    // defaults の既定値 sharedUserDefaults(): loadTuning の既定と同じ上書きの置き場を読むため
    init(bundle: Bundle = .main, defaults: UserDefaults = sharedUserDefaults()) throws {
        self.bundle = bundle
        self.defaults = defaults
        tuning = try loadTuning(bundle: bundle, defaults: defaults)
    }

    /// 同梱の既定値と端末の設定の上書きを読み直し、`tuning` を置き換える。読めない時は投げ、`tuning` を変えない。
    func reload() throws {
        tuning = try loadTuning(bundle: bundle, defaults: defaults)
    }
}

/// 起動時の調整値を用意する。開発者メニューのあるビルド (`DEVELOPER_MENU`) で端末の設定の上書きが壊れていて読めない時は、上書きを消して同梱の既定値で読み直す
/// (開発者メニューは起動の後にしか開けないため、壊れた上書きのままだと起動のたびに止まり、アプリを入れ直すまで抜け出せない)。
/// 同梱の Tuning.json を読めない時と、上書きを消しても読めない時は投げる。
// defaults の既定値 sharedUserDefaults(): loadTuning の既定と同じ上書きの置き場を読むため
func makeTuningStoreAtLaunch(defaults: UserDefaults = sharedUserDefaults()) throws -> TuningStore {
    do {
        return try TuningStore(defaults: defaults)
    } catch {
        #if DEVELOPER_MENU
            defaults.removeObject(forKey: tuningOverridesDefaultsKey)
            return try TuningStore(defaults: defaults)
        #else
            throw error
        #endif
    }
}
