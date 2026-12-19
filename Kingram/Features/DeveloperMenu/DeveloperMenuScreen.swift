#if DEVELOPER_MENU
    import SwiftData
    import SwiftUI
    import UIKit

    extension View {
        /// ナビゲーションバーの右に開発者メニューを開くボタンを足す。NavigationStack の中の画面に付ける。開発者メニューのあるビルド (`DEVELOPER_MENU`) だけにある。
        func developerMenuToolbar() -> some View {
            modifier(DeveloperMenuToolbar())
        }
    }

    /// 開発者メニューを開くボタンと、開いた開発者メニュー。
    private struct DeveloperMenuToolbar: ViewModifier {
        /// 開発者メニューを開いているか
        @State private var isPresented = false

        /// ボタンを足した画面。App Store のスクリーンショットを撮る起動 (`isAppStoreScreenshotRequested()`) ではボタンを足さない
        @ViewBuilder
        func body(content: Content) -> some View {
            if isAppStoreScreenshotRequested() {
                content
            } else {
                buttonAddedContent(content: content)
            }
        }

        /// `content` のナビゲーションバーの右に開発者メニューを開くボタンを足した画面
        private func buttonAddedContent(content: Content) -> some View {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isPresented = true
                        } label: {
                            Image(systemName: "wrench.and.screwdriver")
                        }
                        .tint(Palette.green)
                        .accessibilityLabel("開発者メニュー")
                        .accessibilityIdentifier("developer_menu_open")
                    }
                }
                .sheet(isPresented: $isPresented) {
                    DeveloperMenuScreen()
                }
        }
    }

    extension Notification.Name {
        /// 開発者メニューから記録の画面へ、前の日を今日として開いたままの状態 (開いたまま 0 時を過ぎた状態) にするよう頼む通知
        static let developerMenuKeepRecordScreenOnPreviousDay = Notification.Name("developerMenuKeepRecordScreenOnPreviousDay")
        /// 開発者メニューからつながりの画面へ、1 週間前を「今週」として開いたままの状態 (開いたまま日をまたいだ状態) にするよう頼む通知
        static let developerMenuKeepConnectionScreenOnPreviousWeek = Notification.Name("developerMenuKeepConnectionScreenOnPreviousWeek")
        /// 開発者メニューから腸内SNS の先読み (`GutPostPrefetcher`) へ、1 週間前の日を今日として開いたままの状態 (開いたまま日をまたいだ状態) にするよう頼む通知
        static let developerMenuKeepGutPostPrefetcherOnPreviousWeek = Notification.Name("developerMenuKeepGutPostPrefetcherOnPreviousWeek")
    }

    /// 開発者メニューの操作を実行し、失敗した時は画面の上に出す理由の文字を返す。成功した時は nil (前の失敗の表示を消すため)。
    /// 記録か調整値が変わり得るため、成否を問わず操作の後に `reloadWidgets` で Widget に描き直しを頼む。
    // reloadWidgets の既定値 reloadKingramWidgets: 画面から呼ぶ時は本物の Widget に頼むため (テストは呼ばれたかを数える関数を渡す)
    func developerMenuErrorMessage(operation: () throws -> Void, reloadWidgets: @MainActor () -> Void = reloadKingramWidgets) -> String? {
        defer { reloadWidgets() }
        do {
            try operation()
            return nil
        } catch {
            return "失敗: \(error)"
        }
    }

    /// 直近 7 日 (`now` の 6 日前の 0 時から翌日の 0 時まで) に集めた菌の数を、本番の画面と同じ計算の関数と `tuning` で求めた文字 (「105 匹」)。
    /// 同梱のデータを読めなかった時 (`master` が nil) は「同梱のデータを読めない」を返す。
    // calendar の既定値 .current: 端末の時間帯の日の区切りで記録する本番の画面と同じ日にするため (テストは UTC の暦を渡す)
    func developerMenuCollectedBacteriaText(meals: [MealRecord], stools: [StoolRecord], master: Master?, tuning: Tuning, now: Date, calendar: Calendar = .current) -> String {
        let today = calendar.startOfDay(for: now)
        guard let master,
            let start = calendar.date(byAdding: .day, value: -6, to: today),
            let end = calendar.date(byAdding: .day, value: 1, to: today)
        else {
            return "同梱のデータを読めない"
        }
        return "\(Int(collectedBacteria(meals: meals, stools: stools, interval: DateInterval(start: start, end: end), master: master, tuning: tuning).values.reduce(0, +).rounded())) 匹"
    }

    /// 開発者メニュー。調整値の変更と、見本の記録の出し入れをする (`documents/DIRECTION.md` の「開発者メニュー」)。
    /// 操作の結果を確かめるため、記録の件数と、直近 7 日に集めた菌の数も出す。
    struct DeveloperMenuScreen: View {
        /// アプリ全体が見る調整値
        @Environment(TuningStore.self) private var tuningStore
        /// 記録を書く入れ物
        @Environment(\.modelContext) private var modelContext
        /// 開発者メニューを閉じる
        @Environment(\.dismiss) private var dismiss
        /// うんちの絵文字の雨を降らせるもの
        @Environment(StoolRainCenter.self) private var stoolRainCenter
        /// フォローした人のうんちの知らせを出すもの
        @Environment(StoolNoticeCenter.self) private var stoolNoticeCenter
        /// 全ての食べたもの
        @Query private var meals: [MealRecord]
        /// 全ての歩いた記録
        @Query private var walks: [WalkRecord]
        /// 全てのうんち
        @Query private var stools: [StoolRecord]
        /// 全ての実感
        @Query private var feelings: [FeelingRecord]
        /// 同梱のデータ。読めなかった時は nil で、集めた菌の数を出さない
        @State private var master = try? loadBundledJSON(type: Master.self, resource: "Master")
        /// 直前の操作が失敗した理由。失敗していなければ nil
        @State private var errorMessage: String?
        /// 選んだ自分の腸の投稿を作るモデル (`GutPostModel` の生の値)。選んでいない時は nil
        @AppStorage(selectedGutPostModelUserDefaultsKey) private var savedGutPostModelRawValue: String?
        #if DEBUG
            /// ヘルスケアの前の日に見本の歩数を書き終えたか。UI テストが書き終わりを待つために出す
            @State private var isSampleHealthStepsWritten = false
        #endif

        /// 記録の件数・集めた菌・調整値などを区切りごとに並べた開発者メニュー
        var body: some View {
            NavigationStack {
                Form {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(Palette.add)
                            .accessibilityIdentifier("developer_menu_error")
                    }
                    Section("記録") {
                        countRow(title: "食べたもの", count: meals.count, identifier: "developer_menu_count_meals")
                        countRow(title: "歩いた", count: walks.count, identifier: "developer_menu_count_walks")
                        countRow(title: "うんち", count: stools.count, identifier: "developer_menu_count_stools")
                        countRow(title: "実感", count: feelings.count, identifier: "developer_menu_count_feelings")
                        Button("直近 7 日分の見本の記録を入れる") {
                            perform { try replaceSampleRecords(modelContext: modelContext, now: .now) }
                        }
                        .accessibilityIdentifier("developer_menu_insert_sample_records")
                        Button("記録を全部消す", role: .destructive) {
                            perform { try deleteAllRecords(modelContext: modelContext) }
                        }
                        .accessibilityIdentifier("developer_menu_delete_all_records")
                    }
                    Section("集めた菌") {
                        HStack {
                            Text("直近 7 日")
                            Spacer()
                            Text(developerMenuCollectedBacteriaText(meals: meals, stools: stools, master: master, tuning: tuningStore.tuning, now: .now))
                                .foregroundStyle(Palette.green)
                                .accessibilityIdentifier("developer_menu_collected_bacteria")
                        }
                    }
                    Section("調整値") {
                        Button("既定値に戻す") {
                            perform {
                                removeTuningOverrides()
                                try tuningStore.reload()
                            }
                        }
                        .accessibilityIdentifier("developer_menu_reset_tuning")
                        ForEach(tuningFields) { field in
                            tuningRow(field: field)
                        }
                    }
                    // 押すと開発者メニューを閉じて降らせる (雨はタブの画面の上に降り、開発者メニューの下に隠れるため)
                    Section("うんちの絵文字の雨") {
                        ForEach(StoolForm.allCases, id: \.self) { form in
                            Button("記録した時の雨 (\(form.title))") {
                                dismiss()
                                stoolRainCenter.start(form: form)
                            }
                            .accessibilityIdentifier("developer_menu_stool_rain_\(form.rawValue)")
                        }
                        ForEach([StoolForm?.none] + StoolForm.allCases.map(Optional.some), id: \.self) { form in
                            // "形なし": 形を知らせない人 (設定が切か前の版のアプリ) の知らせを試す選択肢の名前
                            Button("フォローした人の知らせ (\(form?.title ?? "形なし"))") {
                                dismiss()
                                // 差し替えるのはサーバーからの知らせの受け取り (fetchFollowingStoolNotices) だけで、
                                // 札と雨は本番と同じく、知らせが出た時の ContentView の処理が出す
                                // 押すたびに別の ID にする: 同じ知らせは 1 回しか出さないため。5 匹: 旅立った菌がいる時の札の文を出すため
                                stoolNoticeCenter.present(
                                    notices: [
                                        FollowingFeed.StoolNotice(
                                            id: "developer-menu-\(UUID().uuidString)", departedCount: 5, noticedDateTime: .now, form: form)
                                    ],
                                    fetchNumber: stoolNoticeCenter.noticeFetchNumber, now: .now)
                            }
                            .accessibilityIdentifier("developer_menu_friend_stool_notice_\(form?.rawValue ?? "none")")
                        }
                    }
                    Section("日付の変化") {
                        Button("記録の画面を前の日に開いたままにする") {
                            NotificationCenter.default.post(name: .developerMenuKeepRecordScreenOnPreviousDay, object: nil)
                        }
                        .accessibilityIdentifier("developer_menu_keep_record_screen_on_previous_day")
                        Button("つながりの画面を 1 週間前に開いたままにする") {
                            NotificationCenter.default.post(name: .developerMenuKeepConnectionScreenOnPreviousWeek, object: nil)
                        }
                        .accessibilityIdentifier("developer_menu_keep_connection_screen_on_previous_week")
                        Button("腸内SNS の先読みの日を 1 週間前のままにする") {
                            NotificationCenter.default.post(name: .developerMenuKeepGutPostPrefetcherOnPreviousWeek, object: nil)
                        }
                        .accessibilityIdentifier("developer_menu_keep_gut_post_prefetcher_on_previous_week")
                        Button("日付が変わった通知を送る") {
                            NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)
                        }
                        .accessibilityIdentifier("developer_menu_post_significant_time_change")
                    }
                    Section {
                        Picker(
                            "モデル",
                            selection: Binding(
                                get: { selectedGutPostModel(savedRawValue: savedGutPostModelRawValue, hasDeveloperMenu: hasGutPostModelDeveloperMenu) },
                                set: { savedGutPostModelRawValue = $0.rawValue })
                        ) {
                            ForEach(GutPostModel.allCases) { model in
                                Text(model.title).tag(model)
                            }
                        }
                        .accessibilityIdentifier("developer_menu_gut_post_model")
                    } header: {
                        Text("腸内SNS の投稿を作るモデル")
                    } footer: {
                        Text(
                            makePrivateCloudComputeGutPostWriter() == nil
                                ? "このビルドか端末では Private Cloud Compute を使えない (Xcode 27 でのビルドと iOS 27 以降が要る)"
                                : "Private Cloud Compute は今日の記録の一部を Apple のサーバーへ送る。選んだ後は腸内SNS を引いて読み直す")
                    }
                    Section("ヘルスケア") {
                        Button("記録の画面に見本の歩数を出す") {
                            NotificationCenter.default.post(name: .developerMenuShowSampleHealthSteps, object: nil)
                        }
                        .accessibilityIdentifier("developer_menu_show_sample_health_steps")
                        // TestFlight の内部テスト用のビルドには入れない: 利用者の本物のヘルスケアに見本の歩数が混ざるため
                        #if DEBUG
                            Button("ヘルスケアの前の日に見本の歩数を書く") {
                                Task {
                                    do {
                                        // 今日の 0 時の 1 秒前: その時刻が入る日が前の日のため
                                        try await writeSampleHealthSteps(
                                            steps: developerMenuSampleHealthSteps,
                                            interval: dayInterval(date: Calendar.current.startOfDay(for: .now).addingTimeInterval(-1), calendar: .current))
                                        isSampleHealthStepsWritten = true
                                        errorMessage = nil
                                    } catch {
                                        isSampleHealthStepsWritten = false
                                        errorMessage = "失敗: \(error)"
                                    }
                                }
                            }
                            .accessibilityIdentifier("developer_menu_write_sample_health_steps")
                            if isSampleHealthStepsWritten {
                                Text("前の日に見本の歩数を書いた")
                                    .foregroundStyle(Palette.green)
                                    .accessibilityIdentifier("developer_menu_sample_health_steps_written")
                            }
                        #endif
                    }
                    Section("Widget の経過") {
                        Text(kingramWidgetDiagnostics().joined(separator: "\n"))
                            .font(.caption.monospaced())
                            .accessibilityIdentifier("developer_menu_widget_diagnostics")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color(.systemGroupedBackground))
                .tint(Palette.green)
                .navigationTitle("開発者メニュー")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる") {
                            dismiss()
                        }
                        .accessibilityIdentifier("developer_menu_close")
                    }
                }
            }
        }

        /// 記録の種類の名前と件数の行。
        private func countRow(title: String, count: Int, identifier: String) -> some View {
            HStack {
                Text(title)
                Spacer()
                Text("\(count) 件")
                    .foregroundStyle(Color.secondary)
                    .accessibilityIdentifier(identifier)
            }
        }

        /// 調整値 1 つの名前・今の値・増やす減らすボタンの行。
        private func tuningRow(field: TuningField) -> some View {
            Group {
                switch field.kind {
                case .double(let keyPath, let step, let range):
                    Stepper(value: tuningBinding(keyPath: keyPath), in: range(tuningStore.tuning), step: step) {
                        // 小数第 2 位まで: 1 回押した時に変わる量の最小が 0.05 (うんち 1 回で旅立つ菌の割合) のため
                        tuningLabel(title: field.title, value: tuningStore.tuning[keyPath: keyPath].formatted(.number.precision(.fractionLength(0...2))))
                    }
                case .int(let keyPath, let step, let range):
                    Stepper(value: tuningBinding(keyPath: keyPath), in: range(tuningStore.tuning), step: step) {
                        tuningLabel(title: field.title, value: "\(tuningStore.tuning[keyPath: keyPath])")
                    }
                }
            }
            .accessibilityIdentifier("developer_menu_tuning_\(field.id)")
        }

        /// 調整値の名前と今の値。
        private func tuningLabel(title: String, value: String) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                Text(value)
                    .font(.headline)
                    .foregroundStyle(Palette.green)
            }
        }

        /// 調整値 1 つを読み書きする Binding。書くと端末の設定に上書きを書き、読み直して全画面に反映する。
        private func tuningBinding<Value>(keyPath: WritableKeyPath<Tuning, Value>) -> Binding<Value> {
            Binding {
                tuningStore.tuning[keyPath: keyPath]
            } set: { newValue in
                var tuning = tuningStore.tuning
                tuning[keyPath: keyPath] = newValue
                perform {
                    try writeTuningOverrides(tuning: tuning)
                    try tuningStore.reload()
                }
            }
        }

        /// 操作を実行し、失敗した時は理由を画面の上に出す。成功したら前の失敗の理由を消す (Widget の描き直しの依頼は `developerMenuErrorMessage`)。
        private func perform(operation: () throws -> Void) {
            errorMessage = developerMenuErrorMessage(operation: operation)
        }
    }
#endif
