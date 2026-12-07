import SwiftUI

extension EnvironmentValues {
    /// きんぐらむのサーバー。アプリの入口で渡す。Firebase の設定の無いビルドでは nil で、サーバーを使う操作を出さない
    @Entry var kingramServer: (any KingramServer)? = nil
    /// その日に受け取った自分の腸の投稿の置き場所。アプリの入口で渡す。腸の公開の状態を変えた時に捨てるために使う
    @Entry var gutPostCache: GutPostCache? = nil
}
