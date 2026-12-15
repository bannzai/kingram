import HealthKit
import Testing

@testable import Kingram

/// 記録の画面の、ヘルスケアの歩数の行の状態と、行に出す文字と、読み取りの結果の扱いと、見本の歩数の書き込みの順番のテスト。ヘルスケアの実物からの読み取りと許可の画面は OS の画面の操作が要るため、UI テスト (`RecordScreenTests`) が確かめる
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

    /// 読み終えた時に、読み始めた時の回数と今の回数が同じ (その間に別の読み取りも見本の歩数も無い) なら、読んだ状態にする
    @Test func readResultIsAppliedWhenNoOtherReadStarted() {
        #expect(
            healthStepsStateAfterRead(readState: .requested(steps: 100), currentState: .notRequested, startedReadCount: 1, currentReadCount: 1)
                == .requested(steps: 100))
    }

    /// 読んでいる間に別の読み取りが始まった時か見本の歩数が出た時 (今の回数が増えた時) は、古い結果で上書きせず今の状態のままにする
    @Test func readResultIsDiscardedWhenAnotherReadStarted() {
        #expect(
            healthStepsStateAfterRead(readState: .requested(steps: 100), currentState: .requested(steps: 8000), startedReadCount: 1, currentReadCount: 2)
                == .requested(steps: 8000))
        #expect(
            healthStepsStateAfterRead(readState: .notRequested, currentState: .requested(steps: nil), startedReadCount: 3, currentReadCount: 5)
                == .requested(steps: nil))
    }

    /// ヘルスケアを使えない端末では、頼んだかも歩数も読まずに行を出さない
    @Test func readStateOnUnavailableDeviceReadsNothing() async {
        var readNames: [String] = []
        #expect(
            await readHealthStepsState(
                isHealthDataAvailable: false,
                readRequestStatus: {
                    readNames.append("requestStatus")
                    return .unnecessary
                },
                readSteps: {
                    readNames.append("steps")
                    return 8000
                }) == .unavailable)
        #expect(readNames.isEmpty)
    }

    /// 頼んだかを読めなかった (読み取りが投げた) 時は、確かめられない時と同じに行を出さず、歩数を読まない
    @Test func readStateWhenRequestStatusFailsHidesRow() async {
        var readNames: [String] = []
        #expect(
            await readHealthStepsState(
                isHealthDataAvailable: true,
                readRequestStatus: { throw HealthStepsTestError() },
                readSteps: {
                    readNames.append("steps")
                    return 8000
                }) == .unavailable)
        #expect(readNames.isEmpty)
    }

    /// まだ頼んでいない時は連携をすすめ、歩数を読まない
    @Test func readStateBeforeRequestDoesNotReadSteps() async {
        var readNames: [String] = []
        #expect(
            await readHealthStepsState(
                isHealthDataAvailable: true,
                readRequestStatus: { .shouldRequest },
                readSteps: {
                    readNames.append("steps")
                    return 8000
                }) == .notRequested)
        #expect(readNames.isEmpty)
    }

    /// 頼んだ後は歩数を読み、読めた歩数を出す。その日の歩数が無い時は nil にする
    @Test func readStateAfterRequestReadsSteps() async {
        #expect(await readHealthStepsState(isHealthDataAvailable: true, readRequestStatus: { .unnecessary }, readSteps: { 8000 }) == .requested(steps: 8000))
        #expect(await readHealthStepsState(isHealthDataAvailable: true, readRequestStatus: { .unnecessary }, readSteps: { nil }) == .requested(steps: nil))
    }

    /// 頼んだ後に歩数を読めなかった (読み取りが投げた) 時は、歩数が無い時と同じに nil にする
    @Test func readStateWhenStepsFailIsRequestedWithoutSteps() async {
        #expect(
            await readHealthStepsState(isHealthDataAvailable: true, readRequestStatus: { .unnecessary }, readSteps: { throw HealthStepsTestError() })
                == .requested(steps: nil))
    }

    /// 前の書き込みが終わるまで、次の書き込みを始めない
    @Test func nextOperationWaitsForPreviousOperation() async throws {
        let log = OperationLog()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let second = taskAfterPrevious(
            previous: taskAfterPrevious(previous: nil) {
                await log.append(event: "first start")
                for await _ in gate {
                    break
                }
                await log.append(event: "first end")
            }
        ) {
            await log.append(event: "second start")
        }
        while await log.events.isEmpty {
            await Task.yield()
        }
        // 1000 回: 次の書き込みが待たずに始まる実装で、始まった記録が残るまで他の処理に順番を譲るのに足りる回数。待つ実装では何回譲っても記録は増えない
        for _ in 0..<1000 {
            await Task.yield()
        }
        #expect(await log.events == ["first start"])
        openGate.yield()
        try await second.value
        #expect(await log.events == ["first start", "first end", "second start"])
    }

    /// 前の書き込みが失敗した時は、そのエラーを前の書き込みを呼んだ側に投げ、次の書き込みはそのエラーを引き継がずに行う
    @Test func nextOperationRunsAfterPreviousOperationFails() async throws {
        let log = OperationLog()
        let first = taskAfterPrevious(previous: nil) { throw HealthStepsTestError() }
        let second = taskAfterPrevious(previous: first) {
            await log.append(event: "second")
        }
        await #expect(throws: HealthStepsTestError.self) {
            try await first.value
        }
        try await second.value
        #expect(await log.events == ["second"])
    }
}

/// テストの中で、ヘルスケアの読み取りや見本の歩数の書き込みが失敗したことを表すエラー
nonisolated struct HealthStepsTestError: Error {}

/// `taskAfterPrevious` に渡した処理が始まった・終わったことを、起きた順に残す記録
actor OperationLog {
    /// 起きたことの名前。起きた順
    var events: [String] = []

    /// 起きたこと `event` を最後に足す
    func append(event: String) {
        events.append(event)
    }
}
