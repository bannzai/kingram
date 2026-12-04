import SwiftUI

/// 記録の画面。画面を作る issue で中身を差し替えるまでの仮の画面で、画面の名前だけを出す。
struct RecordScreen: View {
    /// 仮の画面
    var body: some View {
        PlaceholderScreen(title: "記録", identifier: "record")
    }
}

#Preview {
    RecordScreen()
}
