import Foundation
import SwiftData

/// `interval` の中 (始まりを含み、終わりを含まない) に食べたものを、食べた日時の順に読む条件
func dayMealsDescriptor(interval: DateInterval) -> FetchDescriptor<MealRecord> {
    // #Predicate の中で DateInterval のプロパティを読むと SwiftData が条件に直せないため、ローカルの値で条件を作る (RecordDayList と同じ)
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<MealRecord> { $0.eatenDateTime >= start && $0.eatenDateTime < end }, sortBy: [SortDescriptor(\.eatenDateTime)])
}

/// `interval` の中 (始まりを含み、終わりを含まない) に歩いた記録を、歩いた日時の順に読む条件
func dayWalksDescriptor(interval: DateInterval) -> FetchDescriptor<WalkRecord> {
    // #Predicate の中で DateInterval のプロパティを読むと SwiftData が条件に直せないため、ローカルの値で条件を作る (RecordDayList と同じ)
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<WalkRecord> { $0.walkedDateTime >= start && $0.walkedDateTime < end }, sortBy: [SortDescriptor(\.walkedDateTime)])
}

/// `interval` の中 (始まりを含み、終わりを含まない) にあったお通じを、あった日時の順に読む条件
func dayStoolsDescriptor(interval: DateInterval) -> FetchDescriptor<StoolRecord> {
    // #Predicate の中で DateInterval のプロパティを読むと SwiftData が条件に直せないため、ローカルの値で条件を作る (RecordDayList と同じ)
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<StoolRecord> { $0.passedDateTime >= start && $0.passedDateTime < end }, sortBy: [SortDescriptor(\.passedDateTime)])
}
