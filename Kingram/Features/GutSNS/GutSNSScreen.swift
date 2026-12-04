import SwiftUI

/// 腸内SNSの画面。画面を作る issue で中身を差し替えるまでの仮の画面で、画面の名前だけを出す。
struct GutSNSScreen: View {
    /// 仮の画面
    var body: some View {
        PlaceholderScreen(title: "腸内SNS", identifier: "gut_sns")
    }
}

#Preview {
    GutSNSScreen()
}
