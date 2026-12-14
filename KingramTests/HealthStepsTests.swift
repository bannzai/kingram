import HealthKit
import Testing

@testable import Kingram

/// 記録の画面の、ヘルスケアの歩数の行の状態と、行に出す文字のテスト。ヘルスケアからの読み取りと許可の画面は OS の画面の操作が要るため、UI テスト (`RecordScreenTests`) が確かめる
@MainActor
struct HealthStepsTests {
    /// ヘルスケアを使えない端末では、頼んだかや歩数によらず行を出さない
    @Test func unavailableDeviceHidesRow() {
        #expect(healthStepsState(isHealthDataAvailable: false, requestStatus: .shouldRequest, steps: nil) == .unavailable)
        #expect(healthStepsState(isHealthDataAvailable: false, requestStatus: .unnecessary, steps: 8000) == .unavailable)
    }

    /// まだ読み取りを頼んでいない時は、歩数があっても出さずに連携をすすめる
    @Test func notRequestedRecommendsConnecting() {
        #expect(healthStepsState(isHealthDataAvailable: true, requestStatus: .shouldRequest, steps: 8000) == .notRequested)
    }

    /// 読み取りを頼んだ後は、その日の歩数を出す。歩数が無い日 (許可していない時を含む) は歩数を nil のまま渡す
    @Test func requestedShowsStepsOfTheDay() {
        #expect(healthStepsState(isHealthDataAvailable: true, requestStatus: .unnecessary, steps: 8000) == .requested(steps: 8000))
        #expect(healthStepsState(isHealthDataAvailable: true, requestStatus: .unnecessary, steps: nil) == .requested(steps: nil))
    }

    /// 頼んだかを確かめられない時は、連携をすすめずに行を出さない
    @Test func unknownRequestStatusHidesRow() {
        #expect(healthStepsState(isHealthDataAvailable: true, requestStatus: .unknown, steps: 8000) == .unavailable)
    }

    /// 歩数は四捨五入した整数を 3 桁区切りで出し、歩数が無い日は「0 歩」と出さない
    @Test func stepsTextRoundsAndGroupsDigits() {
        #expect(healthStepsText(steps: 8000) == "8,000 歩")
        #expect(healthStepsText(steps: 999.4) == "999 歩")
        #expect(healthStepsText(steps: 999.5) == "1,000 歩")
        #expect(healthStepsText(steps: 0) == "0 歩")
        #expect(healthStepsText(steps: nil) == "ヘルスケアにこの日の歩数がありません")
    }
}
