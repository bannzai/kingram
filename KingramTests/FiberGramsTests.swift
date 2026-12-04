import Testing

@testable import Kingram

/// 食べた量に含まれる食物繊維の量の計算のテスト。
struct FiberGramsTests {
    /// 100 g あたり 5.7 g の食材を 100 g 食べると 5.7 g になる (見本のごぼうの値)。
    @Test func hundredGramsGivesThePer100gValue() {
        #expect(fiberGrams(fiberGramsPer100g: 5.7, eatenGrams: 100) == 5.7)
    }

    /// 食べた量に比例する。
    @Test func amountIsProportionalToEatenGrams() {
        // 0.0001: 画面に出す桁 (0.1 g) より十分に小さく、Double の掛け算と割り算の丸めの誤差より大きい幅
        #expect(abs(fiberGrams(fiberGramsPer100g: 6.7, eatenGrams: 45) - 3.015) < 0.0001)
    }

    /// 食べた量が 0 なら 0 になる。
    @Test func zeroGramsGivesZero() {
        #expect(fiberGrams(fiberGramsPer100g: 5.7, eatenGrams: 0) == 0)
    }
}
