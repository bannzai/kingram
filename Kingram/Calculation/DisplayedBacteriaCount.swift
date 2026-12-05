/// 健康への作用の画面で、領域 `effect` の行に出す菌の数 (匹)。研究中の領域は数を出さないため nil を返す。
/// `bacteriaCountsByEffect` は `bacteriaCountsByEffect(collected:master:)` の結果で、キーが無い領域は 0 匹とする。
/// 集めた菌の数は端数を持つため、画面に出す時に四捨五入して整数にする (`collectedBacteria` の「整数にするのは画面に出す時」)。
func displayedBacteriaCount(effect: Effect, bacteriaCountsByEffect: [Effect.ID: Double]) -> Int? {
    guard !effect.isUnderStudy else {
        return nil
    }
    return Int((bacteriaCountsByEffect[effect.id] ?? 0).rounded())
}
