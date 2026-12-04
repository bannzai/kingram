import SwiftUI

/// 中身ができるまでの仮の画面。生成りの背景に画面の名前だけを出す。
struct PlaceholderScreen: View {
    /// どのタブの画面か
    let tab: AppTab

    /// 画面の名前を真ん中に置いた画面
    var body: some View {
        Text(tab.title)
            .font(.title2.bold())
            .foregroundStyle(Palette.ink)
            .accessibilityIdentifier("screen_title_\(tab.id)")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
    }
}
