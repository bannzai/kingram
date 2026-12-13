import SwiftData
import WidgetKit

/// きんぐらむの Widget に描き直しを頼む。今日集めた菌の数が変わり得る記録の変更 (追加・削除) の後に呼ぶ
func reloadKingramWidgets() {
    WidgetCenter.shared.reloadTimelines(ofKind: kingramWidgetKind)
}

/// 記録を 1 件入れて保存し、保存できたら Widget に描き直しを頼む。アプリを閉じる前に端末へ書くため、自動の保存を待たずに保存する。
/// 保存に失敗した時は投げ、描き直しは頼まない (変更は文脈に残り、自動の保存でもう一度書かれる)。
// reloadWidgets の既定値 reloadKingramWidgets: 画面から呼ぶ時は本物の Widget に頼むため (テストは呼ばれたかを数える関数を渡す)
// save の既定値 ModelContext.save: 端末へ書くため (SwiftData は保存を失敗させる入れ物を作れないため、テストは投げる関数を渡す)
func insertRecord(
    record: some PersistentModel,
    context: ModelContext,
    save: @MainActor (ModelContext) throws -> Void = { try $0.save() },
    reloadWidgets: @MainActor () -> Void = reloadKingramWidgets
) throws {
    context.insert(record)
    try save(context)
    reloadWidgets()
}

/// 記録を 1 件消して保存し、保存できたら Widget に描き直しを頼む。保存に失敗した時は投げ、描き直しは頼まない。
// reloadWidgets の既定値 reloadKingramWidgets: 画面から呼ぶ時は本物の Widget に頼むため (テストは呼ばれたかを数える関数を渡す)
// save の既定値 ModelContext.save: 端末へ書くため (SwiftData は保存を失敗させる入れ物を作れないため、テストは投げる関数を渡す)
func deleteRecord(
    record: some PersistentModel,
    context: ModelContext,
    save: @MainActor (ModelContext) throws -> Void = { try $0.save() },
    reloadWidgets: @MainActor () -> Void = reloadKingramWidgets
) throws {
    context.delete(record)
    try save(context)
    reloadWidgets()
}

/// 食べたもの 1 件の量を `grams` (量を空にした時は nil) に書き換えて保存し、保存できたら Widget に描き直しを頼む。保存に失敗した時は投げ、描き直しは頼まない。
// reloadWidgets の既定値 reloadKingramWidgets: 画面から呼ぶ時は本物の Widget に頼むため (テストは呼ばれたかを数える関数を渡す)
// save の既定値 ModelContext.save: 端末へ書くため (SwiftData は保存を失敗させる入れ物を作れないため、テストは投げる関数を渡す)
func updateMealGrams(
    meal: MealRecord,
    grams: Double?,
    context: ModelContext,
    save: @MainActor (ModelContext) throws -> Void = { try $0.save() },
    reloadWidgets: @MainActor () -> Void = reloadKingramWidgets
) throws {
    meal.grams = grams
    try save(context)
    reloadWidgets()
}

/// 利用者が足した活動の種類 `kind` と、その種類の記録を全部消して保存する。保存に失敗した時は投げる。
/// Widget は利用者が足した種類の記録を読まないため、描き直しは頼まない。
// save の既定値 ModelContext.save: 端末へ書くため (SwiftData は保存を失敗させる入れ物を作れないため、テストは投げる関数を渡す)
func deleteCustomActivityKind(
    kind: CustomActivityKind,
    context: ModelContext,
    save: @MainActor (ModelContext) throws -> Void = { try $0.save() }
) throws {
    // #Predicate の中では @Model の値のプロパティを読めないため、ローカルの値で条件を作る
    let kindID = kind.id
    for record in try context.fetch(FetchDescriptor<CustomActivityRecord>(predicate: #Predicate { $0.kindID == kindID })) {
        context.delete(record)
    }
    context.delete(kind)
    try save(context)
}
