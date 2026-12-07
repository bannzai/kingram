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

/// ログインを 1 本にまとめるもの。途中のログインがある間に別の場所からログインを頼まれても、新しく始めずに途中のログインを待たせる。
/// 起動時のログインとサーバーの呼び出しのログインが重なった時に、匿名の利用者を 2 人作らないため
/// (後に終わったログインが今の利用者を置き換え、先の利用者で公開したものを後から操作できなくなるため)
final class SharedSignIn {
    /// ログインしているか
    private let isSignedIn: () -> Bool
    /// ログインする
    private let signIn: () async throws -> Void
    /// 途中のログイン。無い時は nil
    private var inFlightSignIn: Task<Void, any Error>?

    /// `isSignedIn` と `signIn` で作る。class には memberwise init が無いため書く (途中のログインを持つため class にしている)
    init(isSignedIn: @escaping () -> Bool, signIn: @escaping () async throws -> Void) {
        self.isSignedIn = isSignedIn
        self.signIn = signIn
    }

    /// ログインしていなければログインし、終わるまで待つ。途中のログインがあれば、それを待つ。ログインに失敗した時は投げ、次の呼び出しでやり直す
    func signInIfNeeded() async throws {
        if isSignedIn() { return }
        if let inFlightSignIn {
            return try await inFlightSignIn.value
        }
        let newSignIn = Task { try await signIn() }
        inFlightSignIn = newSignIn
        defer { inFlightSignIn = nil }
        try await newSignIn.value
    }
}

/// アプリの匿名ログイン (owner の決定「匿名ログインで始め」。issue #21) を作る。アプリの入口で 1 つだけ作り、起動時のログインと `FirebaseKingramServer` の呼び出しの両方に渡す
func makeAnonymousSignIn() -> SharedSignIn {
    SharedSignIn(isSignedIn: { Auth.auth().currentUser != nil }, signIn: { _ = try await Auth.auth().signInAnonymously() })
}

/// 匿名ログインしていなければ、`anonymousSignIn` で匿名ログインを始める。
/// 失敗しても何もしない (サーバーを呼ぶ時に `FirebaseKingramServer` がもう一度ログインする)
func signInAnonymouslyIfNeeded(anonymousSignIn: SharedSignIn) {
    Task {
        try? await anonymousSignIn.signInIfNeeded()
    }
}
