import XCTest

/// 画面の下の標準のタブバーで、`title` の名前のタブのボタンを返す。標準のタブバーのボタンには identifier を付けられないため、名前で探す
@MainActor
func tabBarButton(app: XCUIApplication, title: String) -> XCUIElement {
    app.tabBars.buttons[title]
}

/// タイトルが `title` の標準のナビゲーションバーを返す。ナビゲーションバーの identifier はタイトルの文字になる
@MainActor
func navigationBar(app: XCUIApplication, title: String) -> XCUIElement {
    app.navigationBars[title]
}

/// UI テストが画面の要素や画面の状態の変化を待つ上限の秒数。
/// 20 秒: CI の runner が詰まった run 47665109793 では、テストのコードが無い区間で XCUITest が 14〜19 秒止まり (73.22 秒→90.94 秒、96.24 秒→115.08 秒)、
/// 5 秒の待ちで「記録」のタブを押してから 10.6 秒後もナビゲーションバーが切り替わっていなかった。その止まりの最大の 19 秒を上回る値にする。
/// 上限なので、要素がすぐ出る時の所要時間は変わらない。止まりが 19 秒を超えて落ちた run が出たら、その run の止まりの秒数で見直す
let uiTestWaitTimeout: TimeInterval = 20

/// タブバーの `title` のタブを押し、そのタイトルのナビゲーションバーが出るまで待つ。
@MainActor
func openTab(app: XCUIApplication, title: String, file: StaticString = #filePath, line: UInt = #line) {
    let button = tabBarButton(app: app, title: title)
    XCTAssertTrue(button.waitForExistence(timeout: uiTestWaitTimeout), "タブ「\(title)」が無い", file: file, line: line)
    tapUntilMatches(
        button: button,
        observed: navigationBar(app: app, title: title),
        condition: NSPredicate(format: "exists == true"),
        failureMessage: "タブ「\(title)」を 3 回押してもナビゲーションバーが出ない (\(tabBarStateDescription(app: app)))",
        file: file,
        line: line
    )
}

/// タブを開けなかった時に原因を見分けるための、今のタブバーと開発者メニューの状態の 1 行を返す。
/// タップが届かずタブが切り替わらなかった時は前のタブが選ばれたままになり、開発者メニュー (シート) が閉じずに画面を覆っている時は「開いたまま」になる
@MainActor
func tabBarStateDescription(app: XCUIApplication) -> String {
    let selectedTabTitles = app.tabBars.buttons.matching(NSPredicate(format: "isSelected == true")).allElementsBoundByIndex.map(\.label)
    return "選ばれているタブ: \(selectedTabTitles.isEmpty ? "なし" : selectedTabTitles.joined(separator: "・"))、開発者メニュー: \(app.buttons["developer_menu_close"].exists ? "開いたまま" : "閉じている")"
}

/// 開発者メニューの調整値を既定値に戻し、開いていなければ開いてから戻す。
/// 調整値の上書きは端末の設定に残り、起動引数 `-inMemoryStore` では消えないため、ほかの UI テストに持ち越さないようにテストの初めと終わりで呼ぶ。
@MainActor
func resetTuning(app: XCUIApplication) {
    let resetButton = app.buttons["developer_menu_reset_tuning"]
    if !resetButton.exists {
        openDeveloperMenu(app: app, navigationBarTitle: "記録")
    }
    XCTAssertTrue(resetButton.waitForExistence(timeout: uiTestWaitTimeout), "既定値に戻すボタンが無い")
    resetButton.tap()
}

/// タイトルが `navigationBarTitle` のナビゲーションバーの右のボタンで開発者メニューを開き、閉じるボタンが出るまで待つ。出なければ押し直す。
/// ほかのタブを開いた後は、タブごとのナビゲーションバーに同じ識別子のボタンが並ぶため、ナビゲーションバーのタイトルで絞る。
/// main の run 48937067437 では、開くボタンの中央へのタップが送られ、XCUITest が割り込みの要素を見つけていないのに、20 秒たっても開発者メニューが出なかった (https://github.com/bannzai/kingram/issues/96 )
@MainActor
func openDeveloperMenu(app: XCUIApplication, navigationBarTitle: String, file: StaticString = #filePath, line: UInt = #line) {
    tapUntilMatches(
        button: navigationBar(app: app, title: navigationBarTitle).buttons["developer_menu_open"],
        observed: app.buttons["developer_menu_close"],
        condition: NSPredicate(format: "exists == true"),
        failureMessage: "開発者メニューを開くボタンを 3 回押しても開発者メニューが出ない (\(tabBarStateDescription(app: app)))",
        file: file,
        line: line
    )
}

/// タイトルが `screenTitle` の画面から開発者メニューを開き、`identifier` のボタンが押せる所までなぞって押して閉じ、その画面の `observed` が `condition` を満たすまで待つ。
/// 満たさなければ開発者メニューを開き直して同じボタンを押し直し、3 回押しても満たさなければ `failureMessage` に `observed` の今の label を添えて落とす。
/// CI の runner では、合成したタップがアプリに効かないことがある。run 48070880709 では「日付が変わった通知を送る」のタップが効かず、日付が前の日のまま落ちた (https://github.com/bannzai/kingram/issues/63 )。
/// 押し直してよいのは、2 回押しても `condition` の結果が変わらないボタンだけ (前の日・前の週に開いたままにするは今の時刻から求め、日付が変わった通知は 2 回目に何も変えず、記録を全部消すは何回押しても 0 件になる)。
/// `beforeFirstTap` があれば、1 回目に押す前 (開発者メニューを開いてボタンまでなぞった後) に呼ぶ
@MainActor
func tapDeveloperMenuButton(
    app: XCUIApplication, screenTitle: String, identifier: String, observed: XCUIElement, condition: NSPredicate, failureMessage: String,
    beforeFirstTap: (() -> Void)? = nil, file: StaticString = #filePath, line: UInt = #line
) {
    let button = app.buttons[identifier]
    var tapCount = 0
    defer { recordRepeatedOperation(elementName: identifier, operationCount: tapCount) }
    // 3 回: 効かなかったタップは 1 回ずつしか観測しておらず (issue #61・#63)、2 回押し直しても効かない時はボタンの側の不具合として落とす
    for attempt in 0..<3 {
        openDeveloperMenu(app: app, navigationBarTitle: screenTitle, file: file, line: line)
        // 6 回: 調整値の 12 行の下にある操作まで、画面 2 枚分あまりをなぞる上限
        for _ in 0..<6 where !(button.exists && button.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(button.exists && button.isHittable, "開発者メニューに \(identifier) が無い", file: file, line: line)
        if attempt == 0 {
            beforeFirstTap?()
        }
        button.tap()
        tapCount += 1
        closeDeveloperMenu(app: app, file: file, line: line)
        XCTAssertTrue(
            navigationBar(app: app, title: screenTitle).waitForExistence(timeout: uiTestWaitTimeout), "開発者メニューを閉じた後に「\(screenTitle)」の画面に戻らない", file: file, line: line)
        // 閉じた後に確かめる: 開発者メニュー (シート) の裏の画面の要素を XCUITest で読めるかは確かめていないため
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: condition, object: observed)], timeout: uiTestWaitTimeout) == .completed {
            return
        }
    }
    XCTFail("\(failureMessage) (\(identifier) を 3 回押した): \(observed.label)", file: file, line: line)
}

/// 開いている開発者メニューを閉じるボタンで閉じ、閉じるボタンが消えるまで待つ。
/// run 48092734321 では、閉じるボタンのタップの後も開発者メニューが閉じず、`LaunchTests.testDeveloperMenuOpensFromEveryTab` が落ちた。
@MainActor
func closeDeveloperMenu(app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let closeButton = app.buttons["developer_menu_close"]
    XCTAssertTrue(closeButton.waitForExistence(timeout: uiTestWaitTimeout), "開発者メニューを閉じるボタンが無い", file: file, line: line)
    tapUntilGone(button: closeButton, failureMessage: "開発者メニューを閉じるボタンを 3 回押しても閉じない", file: file, line: line)
}

/// 押すと消えるボタン (閉じるボタン・メニューの項目) `button` を押し、消えるまで待つ。消えなければ、`button` がまだある時だけ押し直し、3 回押しても消えなければ `failureMessage` で落とす。`button` がある前提。
/// 押し直す前に `button` があるかを見るため、遅れて効いて消えた後に裏の画面を押すことは無い。押した回数の上限 3 回の根拠は `tapUntilMatches` と同じ
@MainActor
func tapUntilGone(button: XCUIElement, failureMessage: String, file: StaticString = #filePath, line: UInt = #line) {
    if !button.exists {
        return
    }
    // 消えた後の要素の識別子は読めないため、押す前に読んでおく
    let name = elementName(button)
    var tapCount = 0
    defer { recordRepeatedOperation(elementName: name, operationCount: tapCount) }
    // 3 回: tapUntilMatches と同じ根拠 (効かなかったタップは 1 回ずつしか観測していない)
    for _ in 0..<3 {
        if !button.exists {
            return
        }
        button.tap()
        tapCount += 1
        if button.waitForNonExistence(timeout: uiTestWaitTimeout) {
            return
        }
    }
    XCTFail(failureMessage, file: file, line: line)
}

/// 押し直しの記録 (`recordRepeatedOperation`) に書く、`element` の識別子を返す。
/// 標準のタブバーのボタンのように識別子を付けられない要素は、識別子の代わりに label を返す
@MainActor
func elementName(_ element: XCUIElement) -> String {
    let identifier = element.identifier
    return identifier.isEmpty ? "label: \(element.label)" : identifier
}

/// UI テストの中で同じ操作 (タップ・なぞる・引っ張る) を `operationCount` 回行った時に、その回数と操作した要素 `elementName` を
/// テストの記録 (xcresult の activity と、その activity の添付) に残す。1 回で済んだ時は何も残さない。
/// 押し直してテストが通った回と 1 回で通った回を、CI の結果から見分けるため (https://github.com/bannzai/kingram/issues/70 )
@MainActor
func recordRepeatedOperation(elementName: String, operationCount: Int) {
    guard operationCount >= 2 else {
        return
    }
    let summary = "操作のやり直し: \(elementName) を \(operationCount) 回操作した"
    XCTContext.runActivity(named: summary) { activity in
        let attachment = XCTAttachment(string: summary)
        attachment.name = "repeated-operation"
        attachment.lifetime = .keepAlways
        activity.add(attachment)
    }
}

/// `button` を押し、`observed` が `condition` (label や存在の条件) を満たすまで待つ。満たさなければ同じボタンを押し直し、3 回押しても満たさなければ `failureMessage` に今の label を添えて落とす。
/// `failureMessage` は落とす時に組み立てるため、落とした時点の画面の状態を文言に含められる
/// CI の runner では、合成したタップがアプリに効かないことがある。run 48028178749 の 1 回目では、見本の記録を入れるタップの後も件数が 4 種類とも 0 件のままで、
/// 押した表示も出なかった (https://github.com/bannzai/kingram/issues/61#issuecomment-7515975225 )。
/// main の run 48040797363 では、菌のタブのタップの後にナビゲーションバーが出ずに落ちた。
/// main の run 48937067437 の開発者メニューを開くボタンと、run 48941461793 の 1 回目のつながりのタブの上の切り替えでも、割り込みの要素が無いのに、中央へのタップの後に画面が変わらなかった (https://github.com/bannzai/kingram/issues/96 )。
/// 押し直してよいのは、同じボタンを 2 回押しても呼び出し側が確かめる結果が変わらない操作だけ (見本の挿入・全部消す・既定値に戻すは何回押しても同じ状態になり、選んだタブや期間・画面の切り替えをもう一度押しても同じタブ・期間・画面のまま。開発者メニューは開いた後に押し直さない。調整値の増減は増えたか減ったかだけを確かめる)。
/// 押した回数の上限 3 回: 効かなかったタップは 1 回だけ観測しており、2 回続けて効かない時はボタンの側の不具合として落とす
@MainActor
func tapUntilMatches(button: XCUIElement, observed: XCUIElement, condition: NSPredicate, failureMessage: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(button.waitForExistence(timeout: uiTestWaitTimeout), "押すボタンが無い: \(button)", file: file, line: line)
    let name = elementName(button)
    var tapCount = 0
    defer { recordRepeatedOperation(elementName: name, operationCount: tapCount) }
    for _ in 0..<3 {
        button.tap()
        tapCount += 1
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: condition, object: observed)], timeout: uiTestWaitTimeout) == .completed {
            return
        }
    }
    // 無い要素の label を読むと XCTest が「要素が見つからない」の失敗を別に記録し、この文言が読みにくくなるため (未確認。代替レビューの指摘)
    XCTFail("\(failureMessage()): \(observed.exists ? observed.label : "(要素なし)")", file: file, line: line)
}

/// 開いている開発者メニューで「直近 7 日分の見本の記録を入れる」を押し、食べたものの件数が 0 件でなくなるまで待つ。
@MainActor
func insertSampleRecordsInDeveloperMenu(app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    tapUntilMatches(
        button: app.buttons["developer_menu_insert_sample_records"],
        observed: app.staticTexts["developer_menu_count_meals"],
        condition: NSPredicate(format: "label != %@", "0 件"),
        failureMessage: "見本の記録を入れるボタンを 3 回押しても食べたものが 0 件のまま",
        file: file,
        line: line
    )
}

/// 開いている開発者メニューで、調整値「食物繊維 1 g あたりに集まる菌の数」の増やすボタンを押し、集めた菌の数が変わるまで待つ。見本の記録が入っている前提。
/// 押し直した後に前のタップが遅れて効くと 2 段増えるが、呼び出し側は「増えた」ことだけを確かめる
@MainActor
func increaseBacteriaPerFiberGramInDeveloperMenu(app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let stepper = app.steppers["developer_menu_tuning_bacteriaPerFiberGram"]
    XCTAssertTrue(stepper.waitForExistence(timeout: uiTestWaitTimeout), "調整値の行が無い", file: file, line: line)
    let collected = app.staticTexts["developer_menu_collected_bacteria"]
    tapUntilMatches(
        // 1 番目のボタンが減らす、2 番目のボタンが増やす (ボタンの名前は端末の言語で変わるため、順で選ぶ)
        button: stepper.buttons.element(boundBy: 1),
        observed: collected,
        condition: NSPredicate(format: "label != %@", collected.label),
        failureMessage: "調整値を増やすボタンを 3 回押しても集めた菌の数が変わらない",
        file: file,
        line: line
    )
}
