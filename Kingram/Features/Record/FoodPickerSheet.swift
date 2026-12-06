import SwiftUI

/// 食べたものを足す画面。食材を名前で絞り込んで選び、量 (g) を入れるか空のまま保存する。
struct FoodPickerSheet: View {
    /// 食材の一覧を引く同梱のデータ
    let master: Master
    /// 保存を押した時に、選んだ食材と量 (g) を渡す。量を入れずに保存した時の量は nil
    let onSave: (Food, Double?) -> Void

    /// 食材の名前の絞り込みの文字
    @State private var query = ""
    /// 足さずに閉じる時に、この画面を閉じる
    @Environment(\.dismiss) private var dismiss

    /// 食材の一覧と、選んだ食材の量の入力
    var body: some View {
        NavigationStack {
            List(matchingFoods(query: query, foods: master.foods)) { food in
                NavigationLink(value: food.id) {
                    HStack {
                        Text(food.name)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if let role = food.role {
                            FoodRoleTag(role: role)
                        }
                    }
                }
                .accessibilityIdentifier("record_food_\(food.id)")
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "食材の名前")
            .navigationTitle("食材を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Food.ID.self) { foodID in
                if let food = master.foods.first(where: { $0.id == foodID }) {
                    MealAmountForm(food: food, onSave: onSave)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .tint(Palette.green)
    }
}

/// 選んだ食材の量 (g) を入れる画面。空のままか、`parseGrams(text:)` が読める数を入れると保存できる。
struct MealAmountForm: View {
    /// 選んだ食材
    let food: Food
    /// 保存を押した時に、食材と量 (g) を渡す。量を入れずに保存した時の量は nil
    let onSave: (Food, Double?) -> Void

    /// 入れている量の文字
    @State private var gramsInput = ""
    /// 保存を押したか。画面が閉じる動きの間にもう一度押して、同じ記録を 2 件入れないために持つ
    @State private var isSaved = false
    /// 量の入力欄に文字を入れられる状態か
    @FocusState private var isGramsFocused: Bool

    /// 量の入力欄と、入れた量に含まれる食物繊維の量
    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("量", text: $gramsInput)
                        .keyboardType(.decimalPad)
                        .focused($isGramsFocused)
                        .accessibilityIdentifier("record_meal_grams")
                    Text("g")
                        .foregroundStyle(Color.secondary)
                }
            } header: {
                HStack {
                    Text(food.name)
                    if let role = food.role {
                        FoodRoleTag(role: role)
                    }
                }
                .textCase(nil)
            } footer: {
                if let grams = parseGrams(text: gramsInput) {
                    Text("食物繊維 \(String(format: "%.1f", fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: grams))) g")
                }
            }
        }
        .navigationTitle("量を入れる")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    if canSaveMeal(isSaved: isSaved, gramsText: gramsInput) {
                        isSaved = true
                        onSave(food, parseGrams(text: gramsInput))
                    }
                }
                .disabled(!canSaveMeal(isSaved: isSaved, gramsText: gramsInput))
                .accessibilityIdentifier("record_meal_save")
            }
        }
        .onAppear { isGramsFocused = true }
    }
}
