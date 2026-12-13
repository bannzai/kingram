import SwiftUI

#if DEVELOPER_MENU
    extension Notification.Name {
        /// 開発者メニューから記録の画面へ、ヘルスケアの歩数の行に見本の歩数を出すよう頼む通知。
        /// CI の simulator のヘルスケアには歩数が無く、許可の画面も OS が出すため、歩数を出した行を UI テストと画像で確かめる時に使う。
        /// 状態は本番と同じ `healthStepsState` で決め、差し替えるのはその入力 (使える端末・頼んだ後・歩数) だけにする。
        /// ヘルスケアへの問い合わせ (`readHealthStepsState` の許可の状態と歩数の読み取り) は通らない
        static let developerMenuShowSampleHealthSteps = Notification.Name("developerMenuShowSampleHealthSteps")
    }

    /// 開発者メニューで出す見本の歩数。8,000 歩: 3 桁区切りの「,」が入る桁で、1 日に歩く歩数としてありそうな数のため
    let developerMenuSampleHealthSteps: Double = 8000
#endif

/// 記録の画面の歩いた時間の区切りに置く、ヘルスケアの歩数の行。
/// `state` が `.notRequested` の時は連携をすすめる文とボタンを、`.requested` の時はその日の歩数を出す。`.unavailable` の時は置かない前提。
/// ボタンを押すと `onConnect` を呼ぶ。
/// 歩数は保存せず、サーバーにも送らず、菌の数にも使わない (`documents/DIRECTION.md`「決めたこと」の 2026-12-12 のヘルスケアの行)
struct HealthStepsRow: View {
    /// 行の状態
    let state: HealthStepsState
    /// 「ヘルスケアとつなぐ」を押した時に呼ぶ
    let onConnect: () -> Void

    /// 状態に合わせて、連携をすすめる文とボタン、または歩数を出す
    var body: some View {
        switch state {
        case .unavailable:
            EmptyView()
        case .notRequested:
            VStack(alignment: .leading, spacing: 8) {
                Text("ヘルスケアとつなぐと\nこの日の歩数がここに出ます")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
                Button(action: onConnect) {
                    Label("ヘルスケアとつなぐ", systemImage: "heart.text.square")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.green)
                }
                .accessibilityIdentifier("record_health_connect")
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("record_health_steps_row")
        case .requested(let steps):
            HStack {
                Text("ヘルスケアの歩数")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(healthStepsText(steps: steps))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
                    .accessibilityIdentifier("record_health_steps")
            }
            .foregroundStyle(Color.primary)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("record_health_steps_row")
        }
    }
}
