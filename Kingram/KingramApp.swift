import SwiftData
import SwiftUI

/// きんぐらむのアプリの入口。保存データの入れ物と調整値をここで 1 つずつ作り、全画面に渡す。
@main
struct KingramApp: App {
    /// 記録を保存する入れ物。アプリで 1 つだけ作る
    private let modelContainer: ModelContainer
    /// アプリ全体が見る調整値
    private let tuningStore: TuningStore
    /// 同梱のデータ (Master.json)
    private let master: Master
    /// 腸内SNS の同梱の見本の投稿の全部 (SampleGutPosts.json)。投稿を作れない時・許可が無い時に出し、Private Cloud Compute に渡す書き方の手本にも使う
    private let sampleGutPosts: [GutPost]
    /// UI テストが起動引数で頼んだ時だけ使う、画面の段階ごとの表示を確かめるための `GutPostSource`。頼んでいない時は nil
    private let uiTestGutPostSource: (any GutPostSource)?
    /// 自分の腸の投稿を書く Private Cloud Compute のモデル (`makeGutPostWriter(bacteria:)`)。このビルド・端末で使えない時と UI テストは nil
    private let gutPostWriter: (any GutPostWriter)?
    /// サーバー。UI テストが起動引数で頼んだ時は差し替え、Firebase の設定の無いビルドでは nil
    private let server: (any KingramServer)?
    /// 起動時にメンテナンス中かを読むか。本番のサーバーを使う時と、UI テストがメンテナンス中の画面を頼んだ時だけ読む (ほかの UI テストの結果を外の状態で変えないため)
    private let readsMaintenanceState: Bool
    /// 起動時にメンテナンス中かを読む処理。本番は状態の URL を読み、UI テストが頼んだ時は決まった状態を返す
    private let fetchMaintenanceStateOnLaunch: () async -> MaintenanceState
    /// その日に受け取った自分の腸の投稿の置き場所
    private let gutPostCache: GutPostCache
    /// 開かれた招待のリンクのフォローの ID を、腸内SNS の画面へ渡す受け口
    @State private var invitationInbox = InvitationInbox()
    /// フォローしている人のうんちの知らせを 1 回ずつ出すもの
    @State private var stoolNoticeCenter: StoolNoticeCenter
    /// 外部の AI に送ることへの利用者の答え
    @State private var aiConsentStore = makeAIConsentStore()
    /// 腸を公開している人が決める、フォローした人へのうんちの知らせの設定と、端末が確かめた公開の状態
    @State private var gutSharingSettings: GutSharingSettings
    /// うんちの絵文字の雨を降らせるもの
    @State private var stoolRainCenter = StoolRainCenter()
    /// 開発者メニューで選んだ、自分の腸の投稿を作るモデル (`GutPostModel` の生の値)。選んでいない時は nil。App Store で配るビルドでは読んでも使わない (`selectedGutPostModel(savedRawValue:hasDeveloperMenu:)`)
    @AppStorage(selectedGutPostModelUserDefaultsKey) private var savedGutPostModelRawValue: String?

    /// 保存データの入れ物・調整値・同梱のデータ・腸内SNS の見本の投稿を用意する。用意できない時はアプリを止める
    init() {
        let uiTestServer = makeUITestKingramServerIfRequested()
        let isFirebaseConfigured = uiTestServer == nil && configureFirebaseIfAvailable()
        let anonymousSignIn = makeAnonymousSignIn()
        if isFirebaseConfigured {
            signInAnonymouslyIfNeeded(anonymousSignIn: anonymousSignIn)
        }
        server = uiTestServer ?? (isFirebaseConfigured ? FirebaseKingramServer(anonymousSignIn: anonymousSignIn) : nil)
        let uiTestMaintenanceState = makeUITestMaintenanceStateIfRequested()
        readsMaintenanceState = isFirebaseConfigured || uiTestMaintenanceState != nil
        fetchMaintenanceStateOnLaunch = { [uiTestMaintenanceState] in
            if let uiTestMaintenanceState { return uiTestMaintenanceState }
            return await fetchMaintenanceState(url: kingramMaintenanceStateURL, session: .shared)
        }
        gutPostCache = GutPostCache(
            fileURL: isStoredInMemoryOnlyRequested()
                // UI テストは起動ごとに別のファイルにし、前の起動で受け取った投稿を持ち越さない
                ? URL.temporaryDirectory.appending(path: "ReceivedGutPosts-\(UUID().uuidString).json") : defaultGutPostCacheURL())
        // UI テストは出した知らせを覚えず、前の起動で出した知らせを持ち越さない
        _stoolNoticeCenter = State(initialValue: StoolNoticeCenter(userDefaults: isStoredInMemoryOnlyRequested() ? nil : .standard))
        // UI テストは知らせの設定と公開の状態を覚えず、前の起動の設定を持ち越さない
        _gutSharingSettings = State(initialValue: GutSharingSettings(userDefaults: isStoredInMemoryOnlyRequested() ? nil : .standard))
        do {
            modelContainer = try makeModelContainer(isStoredInMemoryOnly: isStoredInMemoryOnlyRequested())
            tuningStore = try makeTuningStoreAtLaunch()
            master = try loadBundledJSON(type: Master.self, resource: "Master")
            sampleGutPosts = try loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
            uiTestGutPostSource = makeUITestGutPostSourceIfRequested()
            gutPostWriter = makeGutPostWriter(bacteria: master.bacteria)
            #if DEBUG && DEVELOPER_MENU
                if isAppStoreScreenshotRequested() {
                    try replaceSampleRecords(modelContext: modelContainer.mainContext, now: .now)
                }
            #endif
        } catch {
            // 保存データの入れ物と同梱の調整値・データ・見本の投稿は、アプリの作りが正しければ必ず用意できる (壊れた上書きは makeTuningStoreAtLaunch が消して読み直す)。用意できない時は作りの誤りなので止める
            fatalError("起動に要るものを用意できない: \(error)")
        }
    }

    /// 6 つのタブの画面を出す window
    var body: some Scene {
        WindowGroup {
            MaintenanceResolver(isEnabled: readsMaintenanceState, fetchState: fetchMaintenanceStateOnLaunch) {
                rootView()
                    .environment(tuningStore)
                    .environment(\.master, master)
                    .environment(\.kingramServer, server)
                    .environment(\.gutPostCache, gutPostCache)
                    .environment(invitationInbox)
                    .environment(stoolNoticeCenter)
                    .environment(aiConsentStore)
                    .environment(gutSharingSettings)
                    .environment(stoolRainCenter)
                    // 件数の調整値を init ではなく body で読み、開発者メニューの上書きの後に作り直される source を渡すため
                    .environment(
                        \.gutPostSource,
                        uiTestGutPostSource
                            ?? gutPostSource(model: selectedGutPostModel(savedRawValue: savedGutPostModelRawValue, hasDeveloperMenu: hasGutPostModelDeveloperMenu)))
            }
            .onOpenURL { url in
                invitationInbox.followCode = followCode(invitationURL: url)
            }
        }
        .modelContainer(modelContainer)
    }

    /// 最初に出す画面。UI テストが App Store のスクリーンショットを頼んだ時は、頼んだタブを選んだ画面を見出しと端末の枠に入れ、それ以外は 5 つのタブの画面を出す
    @ViewBuilder private func rootView() -> some View {
        #if DEBUG
            if let screenshotTab = appStoreScreenshotTab() {
                AppStoreScreenshotPage(tab: screenshotTab) {
                    ContentView(initialTab: screenshotTab)
                }
            } else {
                ContentView()
            }
        #else
            ContentView()
        #endif
    }

    /// `model` で自分の腸の投稿を作る `GutPostSource` を返す。件数の調整値を読むため body から呼ぶ
    private func gutPostSource(model: GutPostModel) -> any GutPostSource {
        DailyGutPostSource(
            generator: makeGutPostGenerator(
                model: model, writer: gutPostWriter, server: server, master: master, samplePosts: sampleGutPosts),
            server: server,
            sampleSource: SampleGutPostSource(samplePosts: sampleGutPosts, postsPerOpen: tuningStore.tuning.gutPostsPerOpen),
            cache: gutPostCache,
            isSendingAllowed: { [aiConsentStore] feature in aiConsentStore.isAllowed(feature: feature) },
            sharingSettings: gutSharingSettings)
    }
}

/// 自分の腸の投稿を書く Private Cloud Compute のモデルを作る。このビルド・端末で使えない時は nil。
/// UI テスト (`-inMemoryStore`) では本物を作らない: Private Cloud Compute が投稿を返すかは実行する環境と時刻で変わり (issue #126)、
/// 使えるかで腸内SNS の許可の画面が出るかも変わり、UI テストの結果が揺れるため。
/// UI テストが起動引数 `-uiTestGutPostWriter` を渡した時だけ、`bacteria` の最初の菌を書き手にする `UITestGutPostWriter` を作る (菌が無い時は nil)。
/// 開発者メニューで差し替えると、画面を開いた時の 1 回目の受け取りを差し替えられないため、起動引数で受け取る。差し替えは DEBUG ビルドだけで効く
private func makeGutPostWriter(bacteria: [Bacterium]) -> (any GutPostWriter)? {
    #if DEBUG
        if let runs = recordedGutPostRunsFromLaunchArguments(), !runs.isEmpty {
            return UITestRecordedGutPostWriter(runs: runs)
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestGutPostWriter") {
            return bacteria.first.map { UITestGutPostWriter(authorBacteriumID: $0.id) }
        }
        if isStoredInMemoryOnlyRequested() { return nil }
    #endif
    return makePrivateCloudComputeGutPostWriter()
}

/// 外部の AI に送ることへの答えを持つものを作る。UI テスト (`-inMemoryStore`) は答えを書かず、前の起動の答えを持ち越さない。
/// UI テストが起動引数 `-uiTestAIConsentAllowed` を渡した時は、どの機能も許可した状態で始める (説明の画面を通らずにサーバーの機能を確かめるため)。
/// 腸内SNS の先読みが最初の画面の裏で送るかを決めるため、アプリの起動完了前に答えが要り、開発者メニューではなく起動引数で受け取る。DEBUG ビルドだけで効く
private func makeAIConsentStore() -> AIConsentStore {
    let aiConsentStore = AIConsentStore(userDefaults: isStoredInMemoryOnlyRequested() ? nil : .standard)
    #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTestAIConsentAllowed") {
            for feature in AIConsentFeature.allCases {
                aiConsentStore.record(answer: .allowed, feature: feature)
            }
        }
    #endif
    return aiConsentStore
}

/// UI テストが起動引数 `-inMemoryStore` を渡した時だけ、保存データを端末に書かない入れ物にする。腸内SNS の投稿の置き場所も起動ごとに分ける。
/// アプリの起動完了前に入れ物を決める必要があるため、開発者メニューではなく起動引数で受け取る。DEBUG ビルドだけで効く。
private func isStoredInMemoryOnlyRequested() -> Bool {
    #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
    #else
        return false
    #endif
}

/// UI テストが起動引数 `-appStoreScreenshot <タブ>` (タブは `AppTab` の生の値) を渡した時だけ、そのタブを返す。返した時は、App Store のスクリーンショットを撮るため、
/// 起動時に直近 7 日分の見本の記録を入れ、そのタブを見出しと端末の枠に入れて出し、開発者メニューを開くボタンを出さない (App Store で配るビルドに無いボタンを写さないため)。
/// 最初の画面を出す前に記録を入れて写すタブを決める必要があり、開発者メニューの操作では見本を入れる前の画面とボタンが残るため、起動引数で受け取る。DEBUG ビルドだけで効く。
func appStoreScreenshotTab() -> AppTab? {
    #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-appStoreScreenshot"), arguments.indices.contains(flagIndex + 1) else { return nil }
        return AppTab(rawValue: arguments[flagIndex + 1])
    #else
        return nil
    #endif
}

/// UI テストが App Store のスクリーンショットを頼んだか (`appStoreScreenshotTab()` がタブを返すか)
func isAppStoreScreenshotRequested() -> Bool {
    appStoreScreenshotTab() != nil
}

/// UI テストが起動引数で頼んだ時だけ、画面の段階ごとの表示を確かめるための `GutPostSource` を作る。頼んでいない時は nil。
/// `-uiTestGutPostSource` は何回目の受け取りかを返し、`-uiTestGutPostSourceFailing` は失敗し、`-uiTestGutPostSourceEmpty` は 0 件を返し、
/// `-uiTestGutPostSourceNeverReturning` は返さない。腸内SNS の画面が最初に開かれる前に投稿を受け取るものを決める必要があり、
/// 開発者メニューで差し替えると画面を開いた時の 1 回目の受け取りを差し替えられないため、起動引数で受け取る。DEBUG ビルドだけで効く。
private func makeUITestGutPostSourceIfRequested() -> (any GutPostSource)? {
    #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTestGutPostSource") { return UITestGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceFailing") { return UITestFailingGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceEmpty") { return UITestEmptyGutPostSource() }
        if arguments.contains("-uiTestGutPostSourceNeverReturning") { return UITestNeverReturningGutPostSource() }
        return nil
    #else
        return nil
    #endif
}

/// UI テストが起動引数で頼んだ時だけ、サーバーを呼ばない `KingramServer` を作る。頼んでいない時は nil。
/// `-uiTestServer` は決まった答えを返し、`-uiTestServerLimitReached` は AI の操作に上限に達した答えを返し、`-uiTestServerFailing` は AI の操作で通信に失敗する。
/// 腸内SNS の画面が最初に開かれる前にサーバーを決める必要があり、開発者メニューでは最初の呼び出しを差し替えられないため、起動引数で受け取る。DEBUG ビルドだけで効く。
private func makeUITestKingramServerIfRequested() -> (any KingramServer)? {
    #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTestServer") {
            // ?? []: 録った下書きを渡していない UI テストでは、フォローできる人の投稿を決まった 1 件にするため
            return UITestKingramServer(aiAnswerMode: .answer, friendPostDrafts: recordedGutPostRunsFromLaunchArguments()?.last ?? [])
        }
        if arguments.contains("-uiTestServerLimitReached") { return UITestKingramServer(aiAnswerMode: .limitReached, friendPostDrafts: []) }
        if arguments.contains("-uiTestServerFailing") { return UITestKingramServer(aiAnswerMode: .failing, friendPostDrafts: []) }
        return nil
    #else
        return nil
    #endif
}

/// UI テストが起動引数 `-uiTestMaintenance` を渡した時だけ、メンテナンス中の状態 (文と、例のボタン) を返す。頼んでいない時は nil。
/// メンテナンス中の画面は起動の最初に出し分けるため、開発者メニューでは差し替えられず、起動引数で受け取る。DEBUG ビルドだけで効く
private func makeUITestMaintenanceStateIfRequested() -> MaintenanceState? {
    #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-uiTestMaintenance") else { return nil }
        return MaintenanceState(
            maintenance: true, message: "UI テストのメンテナンス中",
            button: MaintenanceState.Button(label: "お知らせを見る", url: URL(string: "https://example.com")!))
    #else
        return nil
    #endif
}
