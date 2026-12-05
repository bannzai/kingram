import SwiftUI

/// きんぐらむがメンテナンス中かを返す URL。Functions の `functions/src/maintenance/reader.ts` と同じ。切り替えは owner が `service-maintenance on kingram` で行う
let kingramMaintenanceStateURL = URL(string: "https://service-maintenance.star-kojiki.workers.dev/kingram")!

/// 状態の `message` が無い時に出す文
private let kingramMaintenanceDefaultMessage = "ただいまメンテナンス中です\nしばらくしてからもう一度開いてください"

/// メンテナンス中の状態 (状態を返す Worker の JSON のうち、アプリが使う項目)。
nonisolated struct MaintenanceState: Equatable, Sendable {
    /// メンテナンス中のボタン
    nonisolated struct Button: Equatable, Sendable {
        /// ボタンの文字
        var label: String
        /// 押した時に開く URL
        var url: URL
    }

    /// メンテナンス中か
    var maintenance: Bool
    /// 画面に出す文。無い時はアプリの既定の文
    var message: String?
    /// 画面に出すボタン。無い時はボタンを出さない
    var button: Button?
}

/// 状態を返す Worker の JSON を読む。`maintenance` が真偽値、`source` が owner・cost・usage のどれか、`changedAt` が文字列の時だけ状態として返し、
/// それ以外は nil (メンテナンス中でないとして扱う)。`message` は空でない文字列の時だけ、`button` は label が空でなく url が http か https の時だけ使う
/// (形の違う項目だけを捨て、切り替えそのものは落とさない。service-maintenance-setup skill の読み方)
nonisolated func parseMaintenanceState(data: Data) -> MaintenanceState? {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let maintenance = object["maintenance"] as? Bool,
        let source = object["source"] as? String, ["owner", "cost", "usage"].contains(source),
        object["changedAt"] is String
    else {
        return nil
    }
    return MaintenanceState(
        maintenance: maintenance,
        message: (object["message"] as? String).flatMap { $0.isEmpty ? nil : $0 },
        button: parseMaintenanceButton(object: object["button"] as? [String: Any]))
}

/// 状態の `button` を読む。label が空でなく url が http か https の時だけ返し、それ以外は nil
nonisolated func parseMaintenanceButton(object: [String: Any]?) -> MaintenanceState.Button? {
    guard let label = object?["label"] as? String, !label.isEmpty,
        let url = (object?["url"] as? String).flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme)
    else { return nil }
    return MaintenanceState.Button(label: label, url: url)
}

/// 状態を読む。待つ上限は 2 秒 (service-maintenance-setup skill の既定。起動を長く待たせないため)。
/// 200 以外・通信の失敗・時間切れ・形の違う応答は、メンテナンス中でないとして扱う (状態の置き場の障害でアプリを止めないため)
nonisolated func fetchMaintenanceState(url: URL, session: URLSession) async -> MaintenanceState {
    let notInMaintenance = MaintenanceState(maintenance: false, message: nil, button: nil)
    var request = URLRequest(url: url)
    request.timeoutInterval = 2
    guard let (data, response) = try? await session.data(for: request),
        (response as? HTTPURLResponse)?.statusCode == 200
    else {
        return notInMaintenance
    }
    return parseMaintenanceState(data: data) ?? notInMaintenance
}

/// アプリの一番上に置き、起動時に 1 回だけメンテナンス中かを読む View。
/// メンテナンス中ならメンテナンス中の画面だけを、そうでなければ `content` を出す。読み終わるまでは背景の色だけを出す。
/// `isEnabled` が false (UI テストと Firebase の設定の無いビルド) の時は読まずに `content` を出す (外の状態で UI テストの結果を変えないため)
struct MaintenanceResolver<Content: View>: View {
    /// 状態を読むか
    let isEnabled: Bool
    /// 状態を読む処理。本番は `fetchMaintenanceState(url:session:)` で状態の URL を読み、UI テストは決まった状態を返す
    let fetchState: () async -> MaintenanceState
    /// メンテナンス中でない時に出す本来の画面
    @ViewBuilder let content: () -> Content

    /// 読んだ状態。読み終わるまでは nil
    @State private var state: MaintenanceState?

    /// 読み終わるまでは背景だけ、メンテナンス中は案内、そうでなければ本来の画面
    var body: some View {
        if !isEnabled || state?.maintenance == false {
            content()
        } else if let state {
            MaintenanceScreen(state: state)
        } else {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
                .task {
                    state = await fetchState()
                }
        }
    }
}

/// メンテナンス中の画面。文と、あればボタンを出す
private struct MaintenanceScreen: View {
    /// 出す状態
    let state: MaintenanceState

    /// 真ん中に文とボタン
    var body: some View {
        // 16pt: 文とボタンを 1 つのまとまりに見せる間隔。15pt: 記録の画面の行の文字 (15pt) と同じ大きさ
        VStack(spacing: 16) {
            Text(state.message ?? kingramMaintenanceDefaultMessage)
                .font(.system(size: 15))
                .multilineTextAlignment(.center)
            if let button = state.button {
                Link(button.label, destination: button.url)
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.green)
            }
        }
        // 24pt: 画面の端から文を離し、長い文でも端に付かない余白
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .accessibilityIdentifier("maintenance_screen")
    }
}
