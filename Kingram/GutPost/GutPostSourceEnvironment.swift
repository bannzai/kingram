import SwiftUI

extension EnvironmentValues {
    /// 腸内SNS の画面が投稿を受け取るもの。アプリの入口で渡す。渡していない時は nil で、画面は失敗の表示を出す
    @Entry var gutPostSource: (any GutPostSource)? = nil
}
