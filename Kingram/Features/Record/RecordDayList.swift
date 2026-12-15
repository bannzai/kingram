import HealthKit
import OSLog
import SwiftData
import SwiftUI

/// 記録の保存に失敗した時に書き出すログ
private let recordLogger = Logger(subsystem: "com.bannzai.kingram", category: "record")

/// 1 日分の記録の一覧。食べたもの・歩いた時間・利用者が足した活動の種類ごと・お通じ・実感の区切りに、その日の記録を並べ、入れる操作を置く。
/// 活動の区切りの見出しには「活動」ではなく種類の名前を出し、歩いた時間の区切りにはヘルスケアの歩数の行を置く。食べたもの・活動・お通じの行は左へなぞると消せる。食べたものの行を押すと量を直す画面を出す。
struct RecordDayList: View {
    /// 並べる日 (その日の 0 時)
    let selectedDay: Date
    /// 食材の名前・食物繊維の量・菌を引く同梱のデータ
    let master: Master
    /// 並べる日の実感の日 (`feltDate(dateTime:timeZone:)` で求めた値)。読む条件と保存する日を同じ値にするため、作った時に 1 回だけ求める
    private let selectedFeltDate: Date

    /// その日の食べたもの (食べた日時の順)
    @Query private var meals: [MealRecord]
    /// その日の歩いた記録 (歩いた日時の順)
    @Query private var walks: [WalkRecord]
    /// 利用者が足した活動の種類 (足した順)
    @Query(sort: \CustomActivityKind.createdDateTime) private var customActivityKinds: [CustomActivityKind]
    /// その日の、利用者が足した種類の記録 (した日時の順)
    @Query private var customActivityRecords: [CustomActivityRecord]
    /// その日のお通じ (あった日時の順)
    @Query private var stools: [StoolRecord]
    /// その日の実感。1 日 1 件
    @Query private var feelings: [FeelingRecord]

    /// 記録を入れて消す入れ物の文脈
    @Environment(\.modelContext) private var modelContext
    /// 食べたものの行の菌の数に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 写真の解析とお通じの知らせを送るサーバー。Firebase の設定の無いビルドでは nil で、写真の入口を出さない
    @Environment(\.kingramServer) private var server
    /// アプリが前面に戻った時に、ヘルスケアの歩数と許可の状態を読み直すために見る
    @Environment(\.scenePhase) private var scenePhase

    /// 食材を選ぶ画面を出しているか
    @State private var isFoodPickerPresented = false
    /// 量を直す画面を出している食べたもの。出していない時は nil
    @State private var editingMeal: MealRecord?
    /// 歩いた時間を入れる画面を出しているか
    @State private var isWalkInputPresented = false
    /// した時間を入れる画面を出している、利用者が足した種類。出していない時は nil
    @State private var inputCustomActivityKind: CustomActivityKind?
    /// 活動の種類を足す画面を出しているか
    @State private var isCustomActivityKindSheetPresented = false
    /// ヘルスケアの歩数の行の状態。ヘルスケアから読むまでは、使えない時と同じに行を出さない
    @State private var healthSteps = HealthStepsState.unavailable
    /// 歩数を読み始めた回数と、開発者メニューから見本の歩数を出した回数の合計。読み終えた時に、その後で別の読み取りが始まるか見本の歩数が出ていないかを見分けるために持つ
    @State private var healthStepsReadCount = 0

    /// `selectedDay` の日の記録を読む一覧を作る。@Query の条件を日ごとに変えるため init で作る
    init(selectedDay: Date, master: Master) {
        self.selectedDay = selectedDay
        self.master = master
        let interval = dayInterval(date: selectedDay, calendar: .current)
        let start = interval.start
        let end = interval.end
        _meals = Query(filter: #Predicate<MealRecord> { $0.eatenDateTime >= start && $0.eatenDateTime < end }, sort: \.eatenDateTime)
        _walks = Query(filter: #Predicate<WalkRecord> { $0.walkedDateTime >= start && $0.walkedDateTime < end }, sort: \.walkedDateTime)
        _customActivityRecords = Query(filter: #Predicate<CustomActivityRecord> { $0.doneDateTime >= start && $0.doneDateTime < end }, sort: \.doneDateTime)
        _stools = Query(filter: #Predicate<StoolRecord> { $0.passedDateTime >= start && $0.passedDateTime < end }, sort: \.passedDateTime)
        let selectedFeltDate = feltDate(dateTime: selectedDay, timeZone: .current)
        self.selectedFeltDate = selectedFeltDate
        // #Predicate の中ではプロパティ (self) を参照できないため、ローカルの値で条件を作る
        _feelings = Query(filter: #Predicate<FeelingRecord> { $0.feltDate == selectedFeltDate })
    }

    /// その日の記録を区切りごとに縦に並べた一覧
    var body: some View {
        List {
            Section {
                ForEach(meals) { meal in
                    // Button で包んだ時に行の中の要素 (食物繊維の量・菌の札) の識別子を UI テストから読めるかを確かめていないため、要素の組み立てを変えずに押す操作だけを足す
                    MealRow(meal: meal, master: master, tuning: tuningStore.tuning)
                        .contentShape(Rectangle())
                        .onTapGesture { editingMeal = meal }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { editingMeal = meal }
                        .swipeActions { deleteButton(record: meal) }
                }
            } header: {
                HStack(spacing: 0) {
                    sectionHeader(title: "食べたもの", addLabel: "食べたものを足す", addIdentifier: "record_add_meal") { isFoodPickerPresented = true }
                    if let server {
                        MealPhotoButton(server: server, master: master) { selections in
                            for selection in selections {
                                insertAndSave(
                                    record: MealRecord(
                                        eatenDateTime: recordDateTime(selectedDay: selectedDay, now: .now, calendar: .current), foodID: selection.food.id,
                                        grams: selection.grams))
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(walks) { walk in
                    HStack {
                        Text("歩いた")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text("\(walk.minutes) 分")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.secondary)
                            .accessibilityIdentifier("record_walk_minutes")
                    }
                    .foregroundStyle(Color.primary)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("record_walk_row")
                    .swipeActions { deleteButton(record: walk) }
                }
                if healthSteps != .unavailable {
                    HealthStepsRow(state: healthSteps) {
                        Task {
                            await requestHealthStepsAuthorization()
                            await reloadHealthSteps()
                        }
                    }
                }
            } header: {
                sectionHeader(title: walkActivityTitle, addLabel: "歩いた時間を足す", addIdentifier: "record_add_walk") { isWalkInputPresented = true }
            }
            ForEach(customActivityKinds) { kind in
                Section {
                    ForEach(customActivityRecords.filter { $0.kindID == kind.id }) { record in
                        HStack {
                            Text(kind.name)
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Text("\(record.minutes) 分")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.secondary)
                                .accessibilityIdentifier("record_custom_activity_minutes")
                        }
                        .foregroundStyle(Color.primary)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("record_custom_activity_row")
                        .swipeActions { deleteButton(record: record) }
                    }
                } header: {
                    sectionHeader(title: kind.name, addLabel: "\(kind.name)の時間を足す", addIdentifier: "record_add_custom_activity") { inputCustomActivityKind = kind }
                }
            }
            Section {
                Button {
                    isCustomActivityKindSheetPresented = true
                } label: {
                    Label("記録する種類を足す", systemImage: "plus")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.green)
                }
                .accessibilityIdentifier("record_add_custom_activity_kind")
            }
            Section {
                StoolFormPicker { form in
                    let stool = StoolRecord(passedDateTime: recordDateTime(selectedDay: selectedDay, now: .now, calendar: .current), form: form)
                    insertAndSave(record: stool)
                    noticeStoolIfToday(newStool: stool)
                }
                ForEach(stools) { stool in
                    HStack {
                        Text(stool.passedDateTime, format: .dateTime.hour().minute())
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                        Spacer()
                        Text(stool.form.title)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.stool)
                            .accessibilityIdentifier("record_stool_form")
                    }
                    .foregroundStyle(Color.primary)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("record_stool_row")
                    .swipeActions { deleteButton(record: stool) }
                }
            } header: {
                sectionHeader(title: "お通じ")
            }
            Section {
                FeelingForm(savedFeeling: feelings.first) { bellyLightness, skinCondition, mood in
                    do {
                        try saveFeeling(feltDate: selectedFeltDate, bellyLightness: bellyLightness, skinCondition: skinCondition, mood: mood, context: modelContext)
                    } catch {
                        recordLogger.error("実感を保存できない: \(error)")
                    }
                }
                // 保存済みの実感が画面の外 (開発者メニューの見本の出し入れ等) で変わった時に、選んでいる段階を保存データに合わせて作り直すため
                .id(feelingFormIdentity(savedFeeling: feelings.first))
            } header: {
                sectionHeader(title: "実感")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .environment(\.locale, Locale(identifier: "ja_JP"))
        .sheet(isPresented: $isFoodPickerPresented) {
            FoodPickerSheet(master: master) { foodIDs in
                for foodID in foodIDs {
                    insertAndSave(record: MealRecord(eatenDateTime: recordDateTime(selectedDay: selectedDay, now: .now, calendar: .current), foodID: foodID, grams: nil))
                }
            }
        }
        .sheet(item: $editingMeal) { meal in
            MealAmountSheet(meal: meal, master: master) { grams in
                do {
                    try updateMealGrams(meal: meal, grams: grams, context: modelContext)
                } catch {
                    recordLogger.error("記録を保存できない: \(error)")
                }
                editingMeal = nil
            }
        }
        .sheet(isPresented: $isWalkInputPresented) {
            ActivityMinutesInputSheet(title: walkActivityTitle, identifierPrefix: "record_walk") { minutes in
                insertAndSave(record: WalkRecord(walkedDateTime: recordDateTime(selectedDay: selectedDay, now: .now, calendar: .current), minutes: minutes))
                isWalkInputPresented = false
            }
        }
        .sheet(item: $inputCustomActivityKind) { kind in
            ActivityMinutesInputSheet(title: "\(kind.name)の時間", identifierPrefix: "record_custom_activity") { minutes in
                insertAndSave(
                    record: CustomActivityRecord(kindID: kind.id, doneDateTime: recordDateTime(selectedDay: selectedDay, now: .now, calendar: .current), minutes: minutes))
                inputCustomActivityKind = nil
            }
        }
        .sheet(isPresented: $isCustomActivityKindSheetPresented) {
            CustomActivityKindSheet(kinds: customActivityKinds) { name in
                insertAndSave(record: CustomActivityKind(name: name, createdDateTime: .now))
                isCustomActivityKindSheetPresented = false
            } onDelete: { kind in
                do {
                    try deleteCustomActivityKind(kind: kind, context: modelContext)
                } catch {
                    recordLogger.error("記録を保存できない: \(error)")
                }
            }
        }
        .task(id: selectedDay) {
            await reloadHealthSteps()
        }
        // 画面を開いたまま歩いた分と、設定の app でヘルスケアの許可を変えた分を、前面に戻った時に出す
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await reloadHealthSteps()
            }
        }
        #if DEVELOPER_MENU
            .onReceive(NotificationCenter.default.publisher(for: .developerMenuShowSampleHealthSteps)) { _ in
                healthStepsReadCount += 1
                healthSteps = healthStepsState(
                    isHealthDataAvailable: true, requestStatus: .unnecessary, steps: developerMenuSampleHealthSteps)
            }
        #endif
    }

    /// `selectedDay` の歩数を読み、歩数の行の状態を変える。読んでいる間に別の読み取りが始まるか見本の歩数が出ていた時は、古い結果で上書きしないよう何も変えない
    private func reloadHealthSteps() async {
        healthStepsReadCount += 1
        let startedReadCount = healthStepsReadCount
        let readState = await readHealthStepsState(interval: dayInterval(date: selectedDay, calendar: .current))
        healthSteps = healthStepsStateAfterRead(
            readState: readState, currentState: healthSteps, startedReadCount: startedReadCount, currentReadCount: healthStepsReadCount)
    }

    /// 区切りの見出し
    private func sectionHeader(title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.secondary)
            .textCase(nil)
    }

    /// 右に「＋」を置いた区切りの見出し。「＋」を押すと `onAdd` を呼ぶ
    private func sectionHeader(title: String, addLabel: String, addIdentifier: String, onAdd: @escaping () -> Void) -> some View {
        HStack {
            sectionHeader(title: title)
            Spacer()
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(addLabel)
            .accessibilityIdentifier(addIdentifier)
        }
    }

    /// 行を左へなぞった時に出す、その記録を消すボタン
    private func deleteButton(record: some PersistentModel) -> some View {
        Button(role: .destructive) {
            do {
                try deleteRecord(record: record, context: modelContext)
            } catch {
                recordLogger.error("記録を保存できない: \(error)")
            }
        } label: {
            Label("削除", systemImage: "trash")
        }
    }

    /// 記録を 1 件入れて保存する (`insertRecord`)。失敗した時はログに残す (変更は自動の保存でもう一度書かれる)
    private func insertAndSave(record: some PersistentModel) {
        do {
            try insertRecord(record: record, context: modelContext)
        } catch {
            recordLogger.error("記録を保存できない: \(error)")
        }
    }

    /// 今日のお通じを記録した時、腸を公開していればフォローしている人に知らせてもらう (issue #30)。送るのは今日旅立った菌の数だけで、お通じの形は送らない。
    /// 前の日に足したお通じは知らせない (今のお通じではないため)。失敗しても記録には関わらないため何もしない
    /// `newStool` は足したばかりのお通じ (@Query の並びにまだ入っていないことがあるため渡す)
    private func noticeStoolIfToday(newStool: StoolRecord) {
        guard let server,
            let departedCount = stoolNoticeDepartedCount(
                selectedDay: selectedDay, now: .now, calendar: .current, meals: meals, stools: stools, newStool: newStool, master: master,
                tuning: tuningStore.tuning)
        else { return }
        Task {
            try? await server.noticeStool(departedCount: departedCount)
        }
    }
}

/// 食べたもの 1 件の行。食材と量、食物繊維の量、育菌・補菌の印と、その食材で集まる菌を出す。菌の個数は数字で出さない (issue #121)。
struct MealRow: View {
    /// 出す記録
    let meal: MealRecord
    /// 食材の名前などを引く同梱のデータ
    let master: Master
    /// 集まる菌の数の計算に使う調整値
    let tuning: Tuning

    /// 上の段に食材と量・食物繊維の量、下の段に印と菌の札
    var body: some View {
        let food = master.foods.first { $0.id == meal.foodID }
        // 札には集まる菌の名前だけを出す。四捨五入で 0 匹になる菌 (ごく少ない量) は、集まったと読めないよう札にしない
        let bacteria = displayedCollectedBacteria(meal: meal, master: master, tuning: tuning).filter { $0.count > 0 }
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                // 同梱のデータから外した食材の記録は、名前を引けないため ID を出す。量を入れずに記録した食べたものは量を出さない
                Text("\(food?.name ?? meal.foodID)\(meal.grams.map { " \(gramsText(grams: $0)) g" } ?? "")")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer()
                if let fiberText = fiberGramsText(meal: meal, master: master) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("食物繊維")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                        Text("\(fiberText) g")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Palette.green)
                            .accessibilityIdentifier("record_meal_fiber")
                    }
                }
            }
            if food?.role != nil || !bacteria.isEmpty {
                FlowLayout(spacing: 4) {
                    if let role = food?.role {
                        FoodRoleTag(role: role)
                    }
                    ForEach(bacteria, id: \.bacterium.id) { item in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hexString: item.bacterium.colorHex))
                                .frame(width: 8, height: 8)
                            Text(item.bacterium.name)
                                .font(.system(size: 11))
                                .foregroundStyle(Color.primary)
                        }
                        .padding(.leading, 6)
                        .padding(.trailing, 8)
                        .padding(.vertical, 2)
                        .background(Color(.systemGroupedBackground), in: Capsule())
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("record_meal_bacterium")
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("record_meal_row")
    }
}

/// 育菌・補菌の印
struct FoodRoleTag: View {
    /// 出す印
    let role: FoodRole

    /// 色付きの丸い札に印の名前
    var body: some View {
        Text(role == .grow ? "育菌" : "補菌")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(role == .grow ? Palette.grow : Palette.add, in: Capsule())
    }
}

/// お通じの 5 つの形の選択肢。押すと `onSelect` にその形を渡す。
struct StoolFormPicker: View {
    /// 形を押した時に呼ぶ
    let onSelect: (StoolForm) -> Void

    /// 5 つの形を横に等分して並べる
    var body: some View {
        HStack(spacing: 4) {
            ForEach(StoolForm.allCases, id: \.self) { form in
                Button {
                    onSelect(form)
                } label: {
                    VStack(spacing: 2) {
                        StoolFormIcon(form: form, color: Palette.stool)
                        Text(form.title)
                            .font(.system(size: 10))
                            .lineLimit(1)
                            // 0.8: 幅 375pt の iPhone で 5 等分した幅に「水っぽい」(4 文字) が 10pt で収まらない時に 8pt まで縮めるため
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color(.systemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(form.title)
                .accessibilityIdentifier("record_stool_form_\(form.rawValue)")
            }
        }
    }
}

extension Color {
    /// 同梱のデータの "#RRGGBB" の文字から色を作る。読めない文字は補足の文字の色にする (同梱のデータは MasterTests で形を確かめているため、作りの誤りの時だけ通る)
    init(hexString: String) {
        guard let value = UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) else {
            self = Color.secondary
            return
        }
        self.init(hex: value)
    }
}
