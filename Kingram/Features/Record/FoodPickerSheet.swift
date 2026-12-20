import SwiftUI

/// 食べたものを足す画面。食材を名前で絞り込んで押すと印が付き、もう一度押すと外れる。画面は押しても閉じず、どの閉じ方 (「完了」・下へなぞる) でも、
/// 閉じた時に印の付いている食材を全部渡す (issue #104)。量は記録の行を押して後から直す (issue #89)。
struct FoodPickerSheet: View {
    /// 食材の一覧を引く同梱のデータ
    let master: Master
    /// 画面が閉じた時に、印の付いている食材の ID を印を付けた順に渡す。印が 1 つも無い時は呼ばない
    let onFinish: ([Food.ID]) -> Void

    /// 食材の名前の絞り込みの文字
    @State private var query = ""
    /// 印の付いている食材の ID (印を付けた順)
    @State private var markedFoodIDs: [Food.ID] = []
    /// 「完了」を押した時に、この画面を閉じる
    @Environment(\.dismiss) private var dismiss

    /// 食材の一覧
    var body: some View {
        NavigationStack {
            List(matchingFoods(query: query, foods: master.foods.filter(\.isPickable))) { food in
                let isMarked = markedFoodIDs.contains(food.id)
                Button {
                    markedFoodIDs = foodIDsAfterTap(markedFoodIDs: markedFoodIDs, tappedFoodID: food.id)
                } label: {
                    HStack {
                        Image(systemName: isMarked ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isMarked ? Palette.green : Color.secondary)
                        Text(food.name)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if let role = food.role {
                            FoodRoleTag(role: role)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isMarked ? .isSelected : [])
                .accessibilityIdentifier("record_food_\(food.id)")
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "食材の名前")
            // 名前で絞り込んでいる間も「完了」を隠さない (絞り込んで印を付けた後に、絞り込みをやめなくても閉じられるようにするため)
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .navigationTitle("食材を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .accessibilityIdentifier("record_food_picker_done")
                }
            }
        }
        .tint(Palette.green)
        // 「完了」で閉じても下へなぞって閉じても通るのがこの画面の onDisappear のため、印はここで渡す (どちらで閉じても記録されることは RecordScreenTests が確かめる)
        .onDisappear {
            if !markedFoodIDs.isEmpty {
                onFinish(markedFoodIDs)
                markedFoodIDs = []
            }
        }
    }
}

/// 記録した食べたものの量 (g) を直す画面。空のままか、`parseGrams(text:)` が読める数を入れると保存できる。目安のある食材では 1 つ分の量の目安を出す。
struct MealAmountSheet: View {
    /// 量を直す食べたもの
    let meal: MealRecord
    /// 食材の名前・印・目安を引く同梱のデータ
    let master: Master
    /// 保存を押した時に、入れた量 (g) を渡す。量を空にして保存した時は nil
    let onSave: (Double?) -> Void

    /// 入れている量の文字
    @State private var gramsInput: String
    /// 保存を押したか。画面が閉じる動きの間にもう一度押して、2 回書き換えないために持つ
    @State private var isSaved = false
    /// 量の入力欄に文字を入れられる状態か
    @FocusState private var isGramsFocused: Bool
    /// 直さずに閉じる時に、この画面を閉じる
    @Environment(\.dismiss) private var dismiss

    /// 入力欄に今の量を入れて作る
    init(meal: MealRecord, master: Master, onSave: @escaping (Double?) -> Void) {
        self.meal = meal
        self.master = master
        self.onSave = onSave
        _gramsInput = State(initialValue: mealGramsInputText(grams: meal.grams))
    }

    /// 量の入力欄と、目安と、入れた量に含まれる食物繊維の量
    var body: some View {
        let food = food(id: meal.foodID, master: master)
        NavigationStack {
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
                        // 同梱のデータから外した食材の記録は、名前を引けないため ID を出す
                        Text(food?.name ?? meal.foodID)
                        if let role = food?.role {
                            FoodRoleTag(role: role)
                        }
                    }
                    .textCase(nil)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let guide = food?.amountGuide {
                            Text(amountGuideText(guide: guide))
                                .accessibilityIdentifier("record_meal_amount_guide")
                        }
                        if let food, let grams = parseGrams(text: gramsInput) {
                            Text("食物繊維 \(String(format: "%.1f", fiberGrams(fiberGramsPer100g: food.fiberGramsPer100g, eatenGrams: grams))) g")
                        }
                    }
                }
            }
            .navigationTitle("量を入れる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if canSaveMeal(isSaved: isSaved, gramsText: gramsInput) {
                            isSaved = true
                            onSave(parseGrams(text: gramsInput))
                        }
                    }
                    .disabled(!canSaveMeal(isSaved: isSaved, gramsText: gramsInput))
                    .accessibilityIdentifier("record_meal_save")
                }
            }
            .onAppear { isGramsFocused = true }
        }
        .tint(Palette.green)
    }
}
