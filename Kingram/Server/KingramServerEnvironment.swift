import SwiftUI

extension EnvironmentValues {
    /// きんぐらむのサーバー。アプリの入口で渡す。Firebase の設定の無いビルドでは nil で、サーバーを使う操作を出さない
    @Entry var kingramServer: (any KingramServer)? = nil
}
