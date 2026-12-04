import Foundation
import Observation

/// アプリ全体が見る 1 つの調整値。アプリの入口で 1 つだけ作り、environment で全画面に渡す。
/// 開発者メニューで上書きを書いた後に `reload()` を呼ぶと、アプリを作り直さずに全画面に反映される。
@Observable final class TuningStore {
    /// 今の調整値。同梱の既定値に、DEBUG ビルドでは端末の設定の上書きを重ねたもの
    private(set) var tuning: Tuning
    /// 既定値の Tuning.json を読むバンドル
    private let bundle: Bundle
    /// 上書きを読む端末の設定
    private let defaults: UserDefaults

    /// 調整値を読んで作る。同梱の Tuning.json が無い・読めない時は投げる
    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) throws {
        self.bundle = bundle
        self.defaults = defaults
        tuning = try loadTuning(bundle: bundle, defaults: defaults)
    }

    /// 同梱の既定値と端末の設定の上書きを読み直し、`tuning` を置き換える。読めない時は投げ、`tuning` を変えない。
    func reload() throws {
        tuning = try loadTuning(bundle: bundle, defaults: defaults)
    }
}
