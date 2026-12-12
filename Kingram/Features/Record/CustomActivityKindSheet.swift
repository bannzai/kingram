import SwiftUI

/// 利用者が活動の種類 (例: 水泳) を足す画面。名前を入れて保存すると種類を足す。足してある種類を並べ、左へなぞると消せる。
struct CustomActivityKindSheet: View {
    /// 足してある種類 (足した順)
    let kinds: [CustomActivityKind]
    /// 保存を押した時に、足す種類の名前 (`customActivityKindNameToSave` が返した名前) を渡す
    let onAdd: (String) -> Void
    /// 種類を左へなぞって消した時に、その種類を渡す
    let onDelete: (CustomActivityKind) -> Void

    /// 入れている名前の文字
    @State private var nameInput = ""
    /// 保存を押したか。画面が閉じる動きの間にもう一度押して、同じ種類を 2 つ足さないために持つ
    @State private var isSaved = false
    /// 名前の入力欄に文字を入れられる状態か
    @FocusState private var isNameFocused: Bool
    /// 足さずに閉じる時に、この画面を閉じる
    @Environment(\.dismiss) private var dismiss

    /// 名前の入力欄と、足してある種類の一覧
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("水泳など", text: $nameInput)
                        .focused($isNameFocused)
                        .accessibilityIdentifier("record_custom_activity_kind_name_input")
                } footer: {
                    Text("足した種類は記録の画面に並び、した時間 (分) を入れられます")
                }
                if !kinds.isEmpty {
                    Section {
                        ForEach(kinds) { kind in
                            Text(kind.name)
                                .accessibilityIdentifier("record_custom_activity_kind_row")
                                .swipeActions {
                                    Button(role: .destructive) {
                                        onDelete(kind)
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        Text("足した種類")
                    } footer: {
                        Text("種類を消すと、その種類の記録も消えます")
                    }
                }
            }
            .navigationTitle("記録する種類を足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let name = customActivityKindNameToSave(isSaved: isSaved, text: nameInput, existingNames: kinds.map(\.name)) {
                            isSaved = true
                            onAdd(name)
                        }
                    }
                    .disabled(customActivityKindNameToSave(isSaved: isSaved, text: nameInput, existingNames: kinds.map(\.name)) == nil)
                    .accessibilityIdentifier("record_custom_activity_kind_save")
                }
            }
            .onAppear { isNameFocused = true }
        }
        .tint(Palette.green)
    }
}
