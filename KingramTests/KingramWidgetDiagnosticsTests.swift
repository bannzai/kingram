import Foundation
import Testing

@testable import Kingram

/// Widget の経過の記録 (開発者メニューのあるビルドだけで書く) のテスト。テストは開発者メニューのある DEBUG ビルドで動く。
struct KingramWidgetDiagnosticsTests {
    /// テストごとに名前を変えて空にした専用の端末の設定。Swift Testing はテストを並行に動かすため、同じ名前を使うと互いの書き込みが混ざる
    let defaults: UserDefaults = {
        let suiteName = "KingramWidgetDiagnosticsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }()

    /// 書いた経過を、時刻を付けて古い順に読める。何も書いていない時は空。
    @Test func recordsStepsInOrder() {
        #expect(kingramWidgetDiagnostics(defaults: defaults).isEmpty)
        recordKingramWidgetDiagnostic(step: "記録を読み始めた", now: Date(timeIntervalSince1970: 0), defaults: defaults)
        recordKingramWidgetDiagnostic(step: "描く", now: Date(timeIntervalSince1970: 61), defaults: defaults)
        #expect(kingramWidgetDiagnostics(defaults: defaults) == ["00:00:00 記録を読み始めた", "00:01:01 描く"])
    }

    /// 上限を超えたら古いものから消し、上限の件数だけ残す。
    @Test func keepsOnlyLatestEntries() {
        for index in 0...kingramWidgetDiagnosticsLimit {
            recordKingramWidgetDiagnostic(step: "\(index)", now: Date(timeIntervalSince1970: 0), defaults: defaults)
        }
        let diagnostics = kingramWidgetDiagnostics(defaults: defaults)
        #expect(diagnostics.count == kingramWidgetDiagnosticsLimit)
        #expect(diagnostics.first == "00:00:00 1")
        #expect(diagnostics.last == "00:00:00 \(kingramWidgetDiagnosticsLimit)")
    }
}
