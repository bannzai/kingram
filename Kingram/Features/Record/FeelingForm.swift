import SwiftUI

/// 実感の入力。おなかの軽さ・肌の調子・気分を 5 段階で選び、3 つとも選んだら保存できる。
/// その日の実感が保存済みなら、その値を選んだ状態で始まる。
struct FeelingForm: View {
    /// その日に保存済みの実感。無ければ nil
    let savedFeeling: FeelingRecord?
    /// 保存を押した時に、おなかの軽さ・肌の調子・気分の順に値を渡す
    let onSave: (Int, Int, Int) -> Void

    /// 選んでいるおなかの軽さ
    @State private var bellyLightness: Int?
    /// 選んでいる肌の調子
    @State private var skinCondition: Int?
    /// 選んでいる気分
    @State private var mood: Int?

    /// 保存済みの実感の値を選んだ状態で作る。保存済みの値を @State の初めの値にするため init を書く
    init(savedFeeling: FeelingRecord?, onSave: @escaping (Int, Int, Int) -> Void) {
        self.savedFeeling = savedFeeling
        self.onSave = onSave
        _bellyLightness = State(initialValue: savedFeeling?.bellyLightness)
        _skinCondition = State(initialValue: savedFeeling?.skinCondition)
        _mood = State(initialValue: savedFeeling?.mood)
    }

    /// 3 つの段階の行と保存のボタン
    var body: some View {
        scaleRow(title: "おなかの軽さ", identifier: "belly_lightness", value: $bellyLightness)
        scaleRow(title: "肌の調子", identifier: "skin_condition", value: $skinCondition)
        scaleRow(title: "気分", identifier: "mood", value: $mood)
        Button {
            if let bellyLightness, let skinCondition, let mood {
                onSave(bellyLightness, skinCondition, mood)
            }
        } label: {
            Text("保存")
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .tint(Palette.green)
        .disabled(!canSave)
        .accessibilityIdentifier("record_feeling_save")
    }

    /// 3 つとも選んでいて、保存済みの値と違う時だけ保存できる
    private var canSave: Bool {
        guard let bellyLightness, let skinCondition, let mood else {
            return false
        }
        return savedFeeling?.bellyLightness != bellyLightness || savedFeeling?.skinCondition != skinCondition || savedFeeling?.mood != mood
    }

    /// 段階の 1 行。左に名前、右に 1〜5 の丸を並べ、選んだ段階までの丸を緑にする
    private func scaleRow(title: String, identifier: String, value: Binding<Int?>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink)
            Spacer()
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { level in
                    Button {
                        value.wrappedValue = level
                    } label: {
                        Circle()
                            .fill(level <= (value.wrappedValue ?? 0) ? Palette.green : Palette.line)
                            .frame(width: 16, height: 16)
                            // 32pt: 丸 5 つを並べた幅を行に収めつつ、指で押し分けられる大きさにするため
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(level)")
                    .accessibilityAddTraits(level == value.wrappedValue ? .isSelected : [])
                    .accessibilityIdentifier("record_feeling_\(identifier)_\(level)")
                }
            }
        }
    }
}
