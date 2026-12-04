/// 食べた量 (g) に含まれる食物繊維の量 (g) を返す。
/// - Parameters:
///   - fiberGramsPer100g: 食材 100 g あたりの食物繊維の量 (g)。日本食品標準成分表の値
///   - eatenGrams: 食べた量 (g)
func fiberGrams(fiberGramsPer100g: Double, eatenGrams: Double) -> Double {
    fiberGramsPer100g * eatenGrams / 100
}
