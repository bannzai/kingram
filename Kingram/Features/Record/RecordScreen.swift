import SwiftUI
import UIKit

/// 記録の画面が読む同梱のデータ。アプリの作りが正しければ必ず読めるため、読めない時は作りの誤りとして止める。
/// 同梱のデータをアプリの入口で作って全画面に渡す仕組みはまだ無く、ほかの画面の issue と並行して進むため、記録の画面の中で読む。
let recordScreenMaster: Master = {
    do {
        return try loadBundledJSON(type: Master.self, resource: "Master")
    } catch {
        fatalError("同梱の Master.json を読めない: \(error)")
    }
}()

/// 記録の画面。選んだ日の食べたもの・活動・お通じ・実感を入れ、その日の記録を並べる。日付は前の日・次の日に切り替えられる (今日より先には進めない)。
struct RecordScreen: View {
    /// 記録を入れて並べる日 (その日の 0 時)
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    /// 画面が最後に確かめた今日 (その日の 0 時)。日付が変わったかを見分けるために持つ
    @State private var today = Calendar.current.startOfDay(for: .now)
    /// アプリが前に出ているか。前に戻った時に日付が変わったかを確かめる
    @Environment(\.scenePhase) private var scenePhase

    /// 上に画面の名前と日付の切り替え、その下にその日の記録。DEBUG ビルドではナビゲーションバーの右に開発者メニューを開くボタンを足す
    var body: some View {
        NavigationStack {
            recordContent
                #if DEBUG
                    .developerMenuToolbar()
                #else
                    // 配布のビルドではバーに出すものが無いため、空のバーで画面の名前の行が下がらないように隠す
                    .toolbar(.hidden, for: .navigationBar)
                #endif
        }
    }

    /// 画面の名前と日付の切り替え、その日の記録
    private var recordContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(AppTab.record.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("screen_title_\(AppTab.record.id)")
                Spacer()
                Button {
                    moveSelectedDay(days: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        // 32pt: 実感の丸 (FeelingForm) と同じく、指で押し分けられる大きさにするため
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("前の日")
                .accessibilityIdentifier("record_previous_day")
                Text(recordDateText(date: selectedDay))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
                    .accessibilityIdentifier("record_date")
                Button {
                    moveSelectedDay(days: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        // 32pt: 前の日のボタンと同じ大きさ
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .disabled(Calendar.current.isDateInToday(selectedDay))
                .accessibilityLabel("次の日")
                .accessibilityIdentifier("record_next_day")
            }
            .tint(Palette.green)
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .padding(.top, 8)
            RecordDayList(selectedDay: selectedDay, master: recordScreenMaster)
                // 日を変えた時に、実感の入力中の値を、その日の保存済みの値で作り直すため
                .id(selectedDay)
        }
        .background(Palette.background)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                followDateChange()
            }
        }
        // 開いたまま 0 時を過ぎた時に届く通知
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            followDateChange()
        }
    }

    /// 日付が変わっていたら、今日を選んでいた時だけ新しい今日を選び直す (開いたまま日付が変わった後に入れた記録が、前の日に入らないようにするため)
    private func followDateChange() {
        let newToday = Calendar.current.startOfDay(for: .now)
        selectedDay = selectedDayAfterDateChange(selectedDay: selectedDay, previousToday: today, today: newToday)
        today = newToday
    }

    /// 選んでいる日を `days` 日動かす。今日より先には動かさない
    private func moveSelectedDay(days: Int) {
        guard let movedDay = Calendar.current.date(byAdding: .day, value: days, to: selectedDay), movedDay <= Calendar.current.startOfDay(for: .now) else {
            return
        }
        selectedDay = movedDay
    }
}

/// 記録の画面の日付の文字 (例: 「12月5日 (土)」) を作る書式。画面の文言は日本語だけのため日本語に固定する
private let recordDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ja_JP")
    formatter.dateFormat = "M月d日 (E)"
    return formatter
}()

/// 記録の画面の日付の文字を返す
func recordDateText(date: Date) -> String {
    recordDateFormatter.string(from: date)
}

#Preview {
    RecordScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
