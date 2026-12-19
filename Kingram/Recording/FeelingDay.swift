import Foundation
import SwiftData

/// 実感の記録の `feltDate` に入れる、日を表す時刻を返す。`dateTime` を `timeZone` のグレゴリオ暦で年月日にし、その年月日の UTC の 0 時を返す。
/// 年月日だけを UTC の 0 時の形で持つため、記録した後に端末のタイムゾーンが変わっても、同じ日は同じ値になる。
/// 実感を書く側も、ほかの記録と日で突き合わせる側も、日はこの関数で求める (端末の暦の「同じ日か」で比べると、UTC より西の地域で前の日にずれるため)。
func feltDate(dateTime: Date, timeZone: TimeZone) -> Date {
    // 端末の暦の設定 (和暦・仏暦など) で年がずれないように、グレゴリオ暦を明示する
    var localCalendar = Calendar(identifier: .gregorian)
    localCalendar.timeZone = timeZone
    var utcCalendar = Calendar(identifier: .gregorian)
    utcCalendar.timeZone = .gmt
    guard let date = utcCalendar.date(from: localCalendar.dateComponents([.year, .month, .day], from: dateTime)) else {
        // グレゴリオ暦の年月日は必ず UTC の日時にできる。できない時は作りの誤りなので止める
        preconditionFailure("年月日から UTC の 0 時を作れない: \(dateTime)")
    }
    return date
}

/// 実感を、その日の 1 件として保存する。同じ `feltDate` の記録があれば 3 つの値を書き換え (ID は変えない)、無ければ新しい記録を足す。
/// ただし開発者メニューのあるビルドで、書き換える記録が見本の実感 (`sampleFeelingID`) の時は、新しい ID にして利用者の実感にする。
/// 見本と同じ値で付け直しても、見本の入れ直し (`replaceSampleRecords`) が見本とみなして消さないようにするため。
/// `feltDate` には `feltDate(dateTime:timeZone:)` で求めた値を渡す。同じ日について何回呼んでも、記録は 1 件のまま。保存に失敗した時は投げる。
/// 保存できたら Widget に描き直しを頼む。実感は Widget の数に効かないが、前に保存に失敗して文脈に残っていた食べたもの・うんちの変更が、この保存で一緒に書かれることがあるため。
// reloadWidgets の既定値 reloadKingramWidgets: 画面から呼ぶ時は本物の Widget に頼むため (テストは呼ばれたかを数える関数を渡す)
func saveFeeling(
    feltDate: Date, bellyLightness: Int, skinCondition: Int, mood: Int, context: ModelContext, reloadWidgets: @MainActor () -> Void = reloadKingramWidgets
) throws {
    if let sameDayRecord = try context.fetch(FetchDescriptor<FeelingRecord>(predicate: #Predicate { $0.feltDate == feltDate })).first {
        sameDayRecord.bellyLightness = bellyLightness
        sameDayRecord.skinCondition = skinCondition
        sameDayRecord.mood = mood
        #if DEVELOPER_MENU
            if sameDayRecord.id == sampleFeelingID(feltDate: feltDate) {
                sameDayRecord.id = FeelingRecord.ID()
            }
        #endif
    } else {
        context.insert(FeelingRecord(feltDate: feltDate, bellyLightness: bellyLightness, skinCondition: skinCondition, mood: mood))
    }
    try context.save()
    reloadWidgets()
}
