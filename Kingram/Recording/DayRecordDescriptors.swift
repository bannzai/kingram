import Foundation
import SwiftData

// この 3 つの関数は、RecordDayList と同じく区間の始まりと終わりをローカルの値にしてから #Predicate に渡す。#Predicate の中で引数のプロパティを読む形が SwiftData の条件に直せるかを確かめていないため

/// `interval` の中 (始まりを含み、終わりを含まない) に食べたものを、食べた日時の順に読む条件
func dayMealsDescriptor(interval: DateInterval) -> FetchDescriptor<MealRecord> {
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<MealRecord> { $0.eatenDateTime >= start && $0.eatenDateTime < end }, sortBy: [SortDescriptor(\.eatenDateTime)])
}

/// `interval` の中 (始まりを含み、終わりを含まない) に歩いた記録を、歩いた日時の順に読む条件
func dayWalksDescriptor(interval: DateInterval) -> FetchDescriptor<WalkRecord> {
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<WalkRecord> { $0.walkedDateTime >= start && $0.walkedDateTime < end }, sortBy: [SortDescriptor(\.walkedDateTime)])
}

/// `interval` の中 (始まりを含み、終わりを含まない) にあったうんちを、あった日時の順に読む条件
func dayStoolsDescriptor(interval: DateInterval) -> FetchDescriptor<StoolRecord> {
    let start = interval.start
    let end = interval.end
    return FetchDescriptor(predicate: #Predicate<StoolRecord> { $0.passedDateTime >= start && $0.passedDateTime < end }, sortBy: [SortDescriptor(\.passedDateTime)])
}
