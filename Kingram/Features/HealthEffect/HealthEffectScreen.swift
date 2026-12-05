import SwiftUI

/// 健康への作用の画面。画面を作る issue で中身を差し替えるまでの仮の画面で、画面の名前だけを出す。
struct HealthEffectScreen: View {
    /// 仮の画面
    var body: some View {
        PlaceholderScreen(tab: .healthEffect)
    }
}

#Preview {
    HealthEffectScreen()
}
