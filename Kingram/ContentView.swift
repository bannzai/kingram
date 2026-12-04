import SwiftUI

/// 起動直後に出る画面。画面の下に 6 つのタブを並べ、タブごとの画面を出す。
struct ContentView: View {
    /// 6 つのタブを並べた画面
    var body: some View {
        TabView {
            Tab("記録", systemImage: "square.and.pencil") {
                RecordScreen()
            }
            Tab("つながり", systemImage: "point.3.connected.trianglepath.dotted") {
                ConnectionScreen()
            }
            Tab("健康への作用", systemImage: "heart.text.square") {
                HealthEffectScreen()
            }
            Tab("菌", systemImage: "allergens") {
                BacteriaScreen()
            }
            Tab("ふりかえり", systemImage: "calendar") {
                ReviewScreen()
            }
            Tab("腸内SNS", systemImage: "bubble.left.and.bubble.right") {
                GutSNSScreen()
            }
        }
        .tint(Palette.green)
    }
}

#Preview {
    ContentView()
}
