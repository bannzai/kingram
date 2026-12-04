import SwiftUI

/// 中身ができるまでの仮の画面。生成りの背景に画面の名前だけを出す。
struct PlaceholderScreen: View {
    /// 画面の名前
    let title: String
    /// UI テストから画面を見分けるための名前。`screen_title_<identifier>` を文字に付ける
    let identifier: String

    /// 画面の名前を真ん中に置いた画面
    var body: some View {
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(Palette.ink)
            .accessibilityIdentifier("screen_title_\(identifier)")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
    }
}
