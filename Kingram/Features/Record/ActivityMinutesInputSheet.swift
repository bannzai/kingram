import SwiftUI

/// 活動の時間 (歩いた時間と、利用者が足した種類の時間) を足す画面。1〜1440 の分数を入れると保存できる。
struct ActivityMinutesInputSheet: View {
    /// 画面の題と入力欄の見本の文字 (例: 「歩いた時間」「水泳の時間」)
    let title: String
    /// 入力欄と保存のボタンの accessibilityIdentifier の頭 (`<頭>_minutes_input`・`<頭>_save`)。UI テストが種類ごとに入力欄を探すため、種類ごとに分ける
    let identifierPrefix: String
    /// 保存を押した時に、した時間 (分) を渡す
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
                    TextField(title, text: $minutesInput)
                        .keyboardType(.numberPad)
                        .focused($isMinutesFocused)
                        .accessibilityIdentifier("\(identifierPrefix)_minutes_input")
                    Text("分")
                        .foregroundStyle(Color.secondary)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let minutes = activityMinutesToSave(isSaved: isSaved, text: minutesInput) {
                            isSaved = true
                            onSave(minutes)
                        }
                    }
                    .disabled(activityMinutesToSave(isSaved: isSaved, text: minutesInput) == nil)
                    .accessibilityIdentifier("\(identifierPrefix)_save")
                }
            }
            .onAppear { isMinutesFocused = true }
        }
        .tint(Palette.green)
        // 入力欄が 1 行だけのため、画面の上半分に記録の一覧を見せたまま入れられる半分の高さにする
        .presentationDetents([.medium])
    }
}
