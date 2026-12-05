import FirebaseAppCheck
import FirebaseAuth
import FirebaseCore
import Foundation

/// Firebase を使う準備をする。アプリに `GoogleService-Info.plist` が入っていない時 (CI の UI テスト、設定ファイルを生成していない手元のビルド) は何もせず false を返す。
/// その時はサーバーの機能 (写真の解析・AI の投稿・腸の公開とフォロー) が使えないだけで、記録はこれまでどおり使える。
///
/// App Check は、実機は App Attest、simulator と DEBUG ビルドは debug provider を使う。
/// debug provider の token は、起動時の環境変数 `FIRAAppCheckDebugToken` で渡したものか、無ければ SDK が作ってログに出したものを Firebase に登録して使う。
func configureFirebaseIfAvailable() -> Bool {
    guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else {
        return false
    }
    #if DEBUG || targetEnvironment(simulator)
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
    #else
        AppCheck.setAppCheckProviderFactory(AppAttestProviderFactory())
    #endif
    FirebaseApp.configure()
    return true
}

/// 実機の App Check に App Attest を使うための factory。
private final class AppAttestProviderFactory: NSObject, AppCheckProviderFactory {
    /// App Attest に対応しない端末では nil を返し、App Check の token を付けずに呼ぶ (Functions が断る)
    func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        AppAttestProvider(app: app)
    }
}

/// 匿名ログインしていなければ、匿名ログインを始める (owner の決定「匿名ログインで始め」。issue #21)。
/// 失敗しても何もしない (サーバーを呼ぶ時に `FirebaseKingramServer` がもう一度ログインする)
func signInAnonymouslyIfNeeded() {
    guard Auth.auth().currentUser == nil else { return }
    Task {
        _ = try? await Auth.auth().signInAnonymously()
    }
}
