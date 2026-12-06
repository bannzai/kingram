import SwiftUI

/// 歩いた時間を足す画面。1〜1440 の分数を入れると保存できる。
struct WalkInputSheet: View {
    /// 保存を押した時に、歩いた時間 (分) を渡す
    let onSave: (Int) -> Void

    /// 入れている分数の文字
    @State private var minutesInput = ""
    /// 保存を押したか。画面が閉じる動きの間にもう一度押して、同じ記録を 2 件入れないために持つ
    @State private var isSaved = false
    /// 分数の入力欄に文字を入れられる状態か
    @FocusState private var isMinutesFocused: Bool
    /// 足さずに閉じる時に、この画面を閉じる
    @Environment(\.dismiss) private var dismiss

    /// 分数の入力欄
    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("歩いた時間", text: $minutesInput)
                        .keyboardType(.numberPad)
                        .focused($isMinutesFocused)
                        .accessibilityIdentifier("record_walk_minutes_input")
                    Text("分")
                        .foregroundStyle(Color.secondary)
                }
            }
            .navigationTitle("歩いた時間")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let minutes = walkMinutesToSave(isSaved: isSaved, text: minutesInput) {
                            isSaved = true
                            onSave(minutes)
                        }
                    }
                    .disabled(walkMinutesToSave(isSaved: isSaved, text: minutesInput) == nil)
                    .accessibilityIdentifier("record_walk_save")
                }
            }
            .onAppear { isMinutesFocused = true }
        }
        .tint(Palette.green)
        // 入力欄が 1 行だけのため、画面の上半分に記録の一覧を見せたまま入れられる半分の高さにする
        .presentationDetents([.medium])
    }
}
