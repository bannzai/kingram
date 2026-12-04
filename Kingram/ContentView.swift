import SwiftUI

/// 起動直後に出る画面。記録の画面ができるまでの仮の中身で、アプリの名前だけを出す。
struct ContentView: View {
    var body: some View {
        Text("きんぐらむ")
            .font(.largeTitle)
            .accessibilityIdentifier("app_title")
    }
}

#Preview {
    ContentView()
}
