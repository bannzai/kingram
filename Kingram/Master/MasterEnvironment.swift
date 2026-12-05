import SwiftUI

extension EnvironmentValues {
    /// アプリに同梱したデータの全体。アプリの入口で同梱の Master.json を 1 回だけ読んで渡す。渡していない時は nil
    @Entry var master: Master? = nil
}
