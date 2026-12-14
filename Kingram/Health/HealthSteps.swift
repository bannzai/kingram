import Foundation
import HealthKit

/// 記録の画面の、ヘルスケアの歩数の行の状態。
/// アプリは利用者が歩数の読み取りを許可したかを知れず、許可されていない時は歩数が無いように見える
/// (Apple の文書「your app cannot determine whether or not a user has granted permission to read data. If you are not given permission, it simply appears as if there is no data of the requested type in the HealthKit store.」
/// https://developer.apple.com/documentation/healthkit/hkhealthstore/authorizationstatus(for:) )。そのため、読み取りを頼んだかどうかだけで分ける
enum HealthStepsState: Equatable {
    /// この端末ではヘルスケアを使えないか、読み取りを頼んだかを確かめられない。行を出さない
    case unavailable
    /// まだ歩数の読み取りを頼んでいない。連携をすすめる
    case notRequested
    /// 歩数の読み取りを頼んだ後。`steps` はその日の歩数の合計で、ヘルスケアにその日の歩数が無い時 (読み取りを許可していない時を含む) は nil
    case requested(steps: Double?)
}

/// ヘルスケアを使えるか (`isHealthDataAvailable`)、歩数の読み取りを頼んだか (`requestStatus`)、その日の歩数の合計 (`steps`) から、歩数の行の状態を返す。
/// `requestStatus` が `.unknown` (頼んだかを確かめられない) の時は、連携をすすめても頼めるか分からないため、使えない時と同じに行を出さない
func healthStepsState(isHealthDataAvailable: Bool, requestStatus: HKAuthorizationRequestStatus, steps: Double?) -> HealthStepsState {
    guard isHealthDataAvailable else {
        return .unavailable
    }
    switch requestStatus {
    case .shouldRequest:
        return .notRequested
    case .unnecessary:
        return .requested(steps: steps)
    case .unknown:
        return .unavailable
    @unknown default:
        return .unavailable
    }
}

/// 歩数の行の右に出す文字。歩数が無い日は「0 歩」と出さず、ヘルスケアに無いことを書く (読み取りを許可していないのか歩いていないのかを見分けられないため)
func healthStepsText(steps: Double?) -> String {
    guard let steps else {
        return "ヘルスケアにこの日の歩数がありません"
    }
    return "\(Int(steps.rounded()).formatted(.number.locale(Locale(identifier: "ja_JP")))) 歩"
}

/// アプリで 1 つだけ使うヘルスケアの入れ物。Apple の文書が「You need only a single HealthKit store per app.」としているため
/// (https://developer.apple.com/documentation/healthkit/setting-up-healthkit )。ヘルスケアを使えると確かめた後に初めて読む
private let kingramHealthStore = HKHealthStore()

/// ヘルスケアの「歩数」の種類
private let stepCountType = HKQuantityType(.stepCount)

/// ヘルスケアの歩数を `interval` の間だけ読み、歩数の行の状態を返す。ヘルスケアには書かない。
/// 読み取りを頼んでいない時は歩数を読まない。歩数を読めなかった時 (その日の歩数が無い時を含む) は歩数を nil にする
func readHealthStepsState(interval: DateInterval) async -> HealthStepsState {
    await readHealthStepsState(
        isHealthDataAvailable: HKHealthStore.isHealthDataAvailable(),
        readRequestStatus: { try await kingramHealthStore.statusForAuthorizationRequest(toShare: [], read: [stepCountType]) },
        readSteps: {
            try await HKStatisticsQueryDescriptor(
                predicate: .quantitySample(type: stepCountType, predicate: HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)),
                options: .cumulativeSum
            ).result(for: kingramHealthStore)?.sumQuantity()?.doubleValue(for: .count())
        })
}

/// ヘルスケアを使えるか (`isHealthDataAvailable`) と、歩数の読み取りを頼んだかを読む `readRequestStatus`、その日の歩数の合計を読む `readSteps` から、歩数の行の状態を返す。
/// 使えない時はどちらも呼ばず、頼んだ後 (`.unnecessary`) でない時は `readSteps` を呼ばない。
/// `readRequestStatus` が投げた時は頼んだかを確かめられない (`.unknown`) として扱い、`readSteps` が投げた時は歩数を nil にする
func readHealthStepsState(
    isHealthDataAvailable: Bool, readRequestStatus: () async throws -> HKAuthorizationRequestStatus, readSteps: () async throws -> Double?
) async -> HealthStepsState {
    guard isHealthDataAvailable else {
        return healthStepsState(isHealthDataAvailable: false, requestStatus: .unknown, steps: nil)
    }
    let requestStatus = (try? await readRequestStatus()) ?? .unknown
    guard requestStatus == .unnecessary else {
        return healthStepsState(isHealthDataAvailable: true, requestStatus: requestStatus, steps: nil)
    }
    return healthStepsState(isHealthDataAvailable: true, requestStatus: requestStatus, steps: (try? await readSteps()) ?? nil)
}

/// 歩数を読み終えた時の、歩数の行の状態を返す。
/// 読み始めた時の回数 `startedReadCount` と今の回数 `currentReadCount` (歩数を読み始めた回数と、開発者メニューから見本の歩数を出した回数の合計) が同じ時は読んだ状態 `readState` を返す。
/// 違う時 (読んでいる間に別の読み取りが始まったか、見本の歩数が出た時) は、古い結果で上書きしないよう今の状態 `currentState` を返す
func healthStepsStateAfterRead(
    readState: HealthStepsState, currentState: HealthStepsState, startedReadCount: Int, currentReadCount: Int
) -> HealthStepsState {
    startedReadCount == currentReadCount ? readState : currentState
}

/// ヘルスケアに歩数の読み取りを頼む。初めて頼む時は OS が許可の画面を出す。書き込みは頼まない。
/// 頼めなかった時は何もしない (次に読んだ時も、頼んでいない状態のまま連携をすすめる)
func requestHealthStepsAuthorization() async {
    guard HKHealthStore.isHealthDataAvailable() else {
        return
    }
    try? await kingramHealthStore.requestAuthorization(toShare: [], read: [stepCountType])
}

/// `previous` が終わってから (失敗して終わった時を含む) `operation` を始める Task を返す。`previous` が nil の時はすぐ始める。
/// 返す Task は `operation` が投げたエラーで失敗し、`previous` のエラーは引き継がない
func taskAfterPrevious(previous: Task<Void, any Error>?, operation: @escaping @Sendable () async throws -> Void) -> Task<Void, any Error> {
    Task {
        _ = await previous?.result
        try await operation()
    }
}

#if DEBUG
    /// 最後に始めた見本の歩数の書き込み。次の書き込みは、これが終わってから始める
    private var lastSampleHealthStepsWrite: Task<Void, any Error>?

    /// 開発者メニューから、ヘルスケアの `interval` の日に見本の歩数 `steps` を 1 件書く。歩数がある日の読み取り (`readHealthStepsState`) を CI の simulator で確かめるために使う。
    /// 歩数の書き込みと読み取りを頼み (初めて頼む時は OS が許可の画面を出す)、このアプリが前に `interval` の間に書いた歩数を消してから書くため、何回呼んでも `interval` の間にこのアプリが書いた歩数は 1 件になる。
    /// 書いている間にもう一度呼ばれた時 (開発者メニューを開き直して押した時を含む) は、前の書き込みが終わってから書く。消す処理と書く処理が重なると 2 件になるため。
    /// 頼めなかった時・消せなかった時・書けなかった時はそのエラーを投げる
    func writeSampleHealthSteps(steps: Double, interval: DateInterval) async throws {
        let write = taskAfterPrevious(previous: lastSampleHealthStepsWrite) {
            try await replaceSampleHealthSteps(steps: steps, interval: interval)
        }
        lastSampleHealthStepsWrite = write
        try await write.value
    }

    /// `writeSampleHealthSteps` の 1 回分の、頼む・消す・書くの処理
    private func replaceSampleHealthSteps(steps: Double, interval: DateInterval) async throws {
        try await kingramHealthStore.requestAuthorization(toShare: [stepCountType], read: [stepCountType])
        _ = try await kingramHealthStore.deleteObjects(
            of: stepCountType,
            predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForObjects(from: HKSource.default()),
                HKQuery.predicateForSamples(withStart: interval.start, end: interval.end),
            ]))
        // 日の始まりの 1 時間後から 2 時間後まで: 日の境目に掛かる歩数が前後の日の読み取りに入らないようにするため
        try await kingramHealthStore.save(
            HKQuantitySample(
                type: stepCountType, quantity: HKQuantity(unit: .count(), doubleValue: steps),
                start: interval.start.addingTimeInterval(60 * 60), end: interval.start.addingTimeInterval(2 * 60 * 60)))
    }
#endif
