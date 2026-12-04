import Testing

@testable import Kingram

/// 食べた量に含まれる食物繊維の量の計算のテスト。
struct FiberAmountTests {
    /// 100 g あたり 5.7 g の食材を 100 g 食べると 5.7 g になる (見本のごぼうの値)。
    @Test func hundredGramsGivesThePer100gValue() {
        #expect(FiberAmount.grams(fiberGramsPer100g: 5.7, eatenGrams: 100) == 5.7)
    }

    /// 食べた量に比例する。
    @Test func amountIsProportionalToEatenGrams() {
        #expect(abs(FiberAmount.grams(fiberGramsPer100g: 6.7, eatenGrams: 45) - 3.015) < 0.0001)
    }

    /// 食べた量が 0 なら 0 になる。
    @Test func zeroGramsGivesZero() {
        #expect(FiberAmount.grams(fiberGramsPer100g: 5.7, eatenGrams: 0) == 0)
    }
}
