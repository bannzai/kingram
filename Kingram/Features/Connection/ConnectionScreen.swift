import SwiftData
import SwiftUI

/// つながりの画面が光らせる道筋の起点を返す。
/// 利用者が食材の段で選んだ食材 `selectedFoodID` が食材の段に並ぶ食材 `tierFoodIDs` (`connectionTierFoods`) にあれば、その食材を返す。
/// 選んだ食材が段から外れた時 (成分表から足した食材を選んだまま、見ている期間が変わってその食材を食べていない期間になった時) は、選んでいない時と同じにする。
/// 選んでいない時は、見ている期間に食べたものからたどる「集めた菌」を返す。ただし、食べたもののうち道筋のある食材 `pathFoodIDs` (`foodIDsWithPath`) が 1 つも無い期間では、
/// 光る道筋が無く画面の全部が薄くなるため、同梱のデータの先頭の食材 `firstFoodID` を返す (documents/DIRECTION.md「決めたこと」2026-12-13 の行)。食材が 1 つも無ければ nil
func shownConnectionSelection(selectedFoodID: Food.ID?, tierFoodIDs: Set<Food.ID>, pathFoodIDs: Set<Food.ID>, firstFoodID: Food.ID?) -> ConnectionScreen.Selection? {
    if let selectedFoodID, tierFoodIDs.contains(selectedFoodID) {
        return .food(selectedFoodID)
    }
    return pathFoodIDs.isEmpty ? firstFoodID.map { .food($0) } : .collected
}

/// 食材 `foodIDs` のうち、栄養素への線があり、菌までの道筋をたどれるものを返す。線の無い食材 (卵・鶏むね肉等) と、同梱のデータから消えた食材は入れない。
/// 菌が減る方向の線だけを持つ食材 (牛肉・ベーコン等) も入れない。この一覧は集めた菌の起点で、減る方向は集めた菌に数えないため (`documents/DIRECTION.md` の 2026-12-17 の行)
func foodIDsWithPath(foodIDs: Set<Food.ID>, master: Master) -> Set<Food.ID> {
    Set(master.foods.filter { foodIDs.contains($0.id) && !$0.nutrientIDs.isEmpty }.map(\.id))
}

/// つながりの画面で期間 `period` を呼ぶ名前を返す。菌の画面の切り替え (`BacteriaPeriod.title`) と期間は同じで、1 週間だけを owner の指定の「今週」と呼ぶ (issue #104)。
func connectionPeriodTitle(period: BacteriaPeriod) -> String {
    switch period {
    case .today: "今日"
    case .week: "今週"
    }
}

/// 集めた菌のカードの数の下に出す 1 行を返す。期間 `period` に食べた食材が `eatenFoodCount` 品、そのうち道筋のある食材が `pathFoodCount` 品で、`isSelected` はその食材からの道筋を光らせているか。
func collectedCardMessage(period: BacteriaPeriod, eatenFoodCount: Int, pathFoodCount: Int, isSelected: Bool) -> String {
    let title = connectionPeriodTitle(period: period)
    if eatenFoodCount == 0 {
        return "\(title)食べたものを記録すると ここに菌が集まります"
    }
    if pathFoodCount == 0 {
        return "\(title)食べたものから集まった菌はまだいません"
    }
    return isSelected ? "\(title)食べたものからの道筋が光っています" : "押すと \(title)食べたものからの道筋が光ります"
}

/// つながりの画面。食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用 の 5 段を上から並べて線でつなぎ、
/// 選んだ食材 (または見ている期間に食べた食材の全て) から線をたどって届く要素と線だけを光らせ、ほかの要素を薄くする。
/// 例外として、その食材から出る菌が減る方向の線は破線で描き、線の先の菌は光っていなくても薄くせず減る方向の色の破線の枠で出す。
/// 上に、今日か今週に集めた菌の種類の数を出し、開いた時は今週集めた菌を選んでいる (今週食べたものに道筋のある食材が無い時は、先頭の食材)。段の中は画面の幅で折り返し、5 段が画面に収まらない時は縦にスクロールする。
struct ConnectionScreen: View {
    /// 光らせる道筋の起点。
    enum Selection: Equatable {
        /// 食材 1 つ
        case food(Food.ID)
        /// 集めた菌。見ている期間 (`period`) に食べた食材の全てを起点にする
        case collected
    }

    /// 5 段に並べる同梱のデータ
    var master: Master = .bundled
    /// 集めた菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 端末に保存した食べたもの
    @Query private var meals: [MealRecord]
    /// 端末に保存したうんち (集めた菌の種類を菌の画面の同じ期間と同じ数にするため、旅立った菌を引く)
    @Query private var stools: [StoolRecord]
    /// 集めた菌を見る期間。最初の値の今週は owner の指定 (issue #104)
    @State private var period: BacteriaPeriod = .week
    /// 利用者が食材の段で選んだ食材。nil の時に光らせる起点は `shownConnectionSelection` が決める
    @State private var selectedFoodID: Food.ID?
    /// 「今日」と「今週」の末尾の日を決める時刻。画面を開いたまま日をまたいだ時と、アプリが前に戻った時に今の時刻へ更新する (健康への作用の画面と同じ)
    @State private var now: Date = .now
    /// アプリが前にあるか。前に戻った時に `now` を更新するために見る
    @Environment(\.scenePhase) private var scenePhase

    /// 集めた菌のカード、選んでいる起点の名前、5 段のつながり、選んでいる食材の食物繊維の量と、その食材に菌が減る方向の線があれば減る方向の報告のカード。画面の名前はつながりのタブのナビゲーションバー (`ConnectionTabScreen`) が出す
    var body: some View {
        let interval = period.interval(now: now, calendar: .current)
        let periodEatenFoodIDs = eatenFoodIDs(meals: meals, interval: interval, master: master)
        let pathFoodIDs = foodIDsWithPath(foodIDs: periodEatenFoodIDs, master: master)
        let tierFoods = connectionTierFoods(master: master, eatenFoodIDs: periodEatenFoodIDs)
        let shownSelection = shownConnectionSelection(selectedFoodID: selectedFoodID, tierFoodIDs: Set(tierFoods.map(\.id)), pathFoodIDs: pathFoodIDs, firstFoodID: master.foods.first?.id)
        let shownFoodIDs: Set<Food.ID> =
            switch shownSelection {
            case .food(let foodID): [foodID]
            case .collected: periodEatenFoodIDs
            case nil: []
            }
        let selectedFood: Food? = if case .food(let foodID) = shownSelection { master.foods.first { $0.id == foodID } } else { nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                collectedCard(
                    collectedKindCount: bacteriumCountRows(
                        collected: collectedBacteria(meals: meals, stools: stools, interval: interval, master: master, tuning: tuningStore.tuning),
                        master: master
                    ).count,
                    eatenFoodCount: periodEatenFoodIDs.count,
                    pathFoodCount: pathFoodIDs.count,
                    isSelected: shownSelection == .collected
                )
                HStack(alignment: .firstTextBaseline) {
                    Text("選んでいる食材")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    // 同梱のデータに食材が 1 つも無い時は、選んでいる食材が無いため名前を出さない
                    Text(shownSelection == .collected ? "\(connectionPeriodTitle(period: period))食べたもの \(periodEatenFoodIDs.count) 品" : selectedFood?.name ?? "")
                        .font(.footnote.bold())
                        .foregroundStyle(Color.primary)
                        .accessibilityIdentifier("connection_selected_food_name")
                }
                .padding(.horizontal, 4)
                chain(
                    tierFoods: tierFoods,
                    litNodeIDs: reachableConnectionNodeIDs(foodIDs: shownFoodIDs, master: master),
                    shownFoodIDs: shownFoodIDs,
                    accessibilitySelectedFoodID: selectedFood?.id
                )
                if let selectedFood {
                    fiberCard(food: selectedFood)
                    if !decreasedBacteria(food: selectedFood, master: master).isEmpty {
                        decreaseCard(bacteria: decreasedBacteria(food: selectedFood, master: master))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color(.systemGroupedBackground))
        // 日付が変わった時 (0 時を過ぎた時・時計やタイムゾーンを変えた時) に iOS が送る通知
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = .now
        }
        .onChange(of: scenePhase) { _, phase in
            now = weekReferenceDateAfterScenePhaseChange(current: now, scenePhase: phase, now: .now)
        }
        #if DEVELOPER_MENU
            // 開発者メニューの「つながりの画面を 1 週間前に開いたままにする」: 開いたまま日をまたいだ状態を作り、日付が変わった時と前に戻った時の数え直しを画面から確かめるため
            .onReceive(NotificationCenter.default.publisher(for: .developerMenuKeepConnectionScreenOnPreviousWeek)) { _ in
                if let previousWeek = Calendar.current.date(byAdding: .day, value: -7, to: .now) {
                    now = previousWeek
                }
            }
        #endif
    }

    /// 見ている期間に集めた菌の種類の数 `collectedKindCount` を、同梱のデータの菌の種類の数と並べて出すカード。上に今日と今週の切り替えを置き、切り替えるとその期間の「集めた菌」を選ぶ。
    /// 下の数の部分を押しても「集めた菌」を選び、その期間に食べた `eatenFoodCount` 品の食材の全てからたどる道筋を光らせる。
    /// 食べたもののうち道筋のある食材 `pathFoodCount` 品が 0 の期間では、光らせる道筋が無いため数の部分を押せない。`isSelected` の時は、集めた菌からたどっていることが分かるよう枠を緑にする。
    /// 数える菌は菌の画面の同じ期間の一覧 (`bacteriumCountRows`) と同じにする (2 つの画面で数が食い違わないため)。
    private func collectedCard(collectedKindCount: Int, eatenFoodCount: Int, pathFoodCount: Int, isSelected: Bool) -> some View {
        // 文字の大きさ・余白・角丸は食物繊維のカード (`fiberCard`) にそろえた
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("集めた菌")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer()
                Picker(
                    "集めた菌の期間",
                    selection: Binding(
                        get: { period },
                        set: {
                            period = $0
                            selectedFoodID = nil
                        }
                    )
                ) {
                    ForEach(BacteriaPeriod.allCases) { period in
                        Text(connectionPeriodTitle(period: period)).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityIdentifier("connection_collected_period")
            }
            Button {
                selectedFoodID = nil
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(collectedKindCount)")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.green)
                        Text("/ \(master.bacteria.count) 種類")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                        Spacer()
                    }
                    Text(collectedCardMessage(period: period, eatenFoodCount: eatenFoodCount, pathFoodCount: pathFoodCount, isSelected: isSelected))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pathFoodCount == 0)
            .accessibilityLabel(Text("\(connectionPeriodTitle(period: period))集めた菌 \(collectedKindCount) / \(master.bacteria.count) 種類"))
            .accessibilityIdentifier("connection_collected_bacteria")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        // 2: 食材の要素の枠 (1) より太くし、カードが選ばれていることを枠だけで見分けられるようにした
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isSelected ? Palette.green : Color.clear, lineWidth: 2))
    }

    /// 5 段の要素と段の間の線。食材の段には `tierFoods` (`connectionTierFoods`) を並べる。`litNodeIDs` に入る要素と、`litNodeIDs` に入る要素から出る線を光らせ、ほかの要素を薄くする (菌が減る方向の線の先の菌を除く。下の行)。
    /// 食材の段は、たどっている食材 `shownFoodIDs` から出る線だけを描く (食材の全ての線がほかの食材の上に重なって道筋が読めなくなるため)。
    /// 選択済みと読み上げるのは、食材を 1 つ選んでいる時のその食材 `accessibilitySelectedFoodID` だけにする (集めた菌からたどっている時は、上のカードが選択済み)。
    /// たどっている食材から出る菌が減る方向の線 (`drawnConnectionDecreaseLines`) は、食材から腸内細菌へ破線で描き、線の先の菌を光らない時も減る方向の色の破線の枠で出す (増える方向の道筋と見分けるため)。
    private func chain(tierFoods: [Food], litNodeIDs: Set<String>, shownFoodIDs: Set<Food.ID>, accessibilitySelectedFoodID: Food.ID?) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            tier(label: "食材", color: Palette.green) {
                ForEach(tierFoods) { food in
                    Button {
                        selectedFoodID = food.id
                    } label: {
                        node(id: food.id, name: food.name, color: Palette.green, isLit: litNodeIDs.contains(food.id), dimmedOpacity: tuningStore.tuning.connectionDimmedNodeOpacity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("connection_food_\(food.id)")
                    .accessibilityAddTraits(accessibilitySelectedFoodID == food.id ? .isSelected : [])
                }
            }
            tier(label: "栄養素", color: Palette.connectionNutrient) {
                ForEach(master.nutrients) { node(id: $0.id, name: $0.name, color: Palette.connectionNutrient, isLit: litNodeIDs.contains($0.id), dimmedOpacity: tuningStore.tuning.connectionDimmedNodeOpacity) }
            }
            tier(label: "腸内細菌", color: Palette.connectionBacterium) {
                ForEach(master.bacteria) { bacterium in
                    node(
                        id: bacterium.id,
                        name: bacterium.name,
                        color: Palette.connectionBacterium,
                        isLit: litNodeIDs.contains(bacterium.id),
                        dimmedOpacity: tuningStore.tuning.connectionDimmedNodeOpacity,
                        isDecreased: drawnConnectionDecreaseLines(master: master, shownFoodIDs: shownFoodIDs).contains { $0.to == bacterium.id }
                    )
                }
            }
            tier(label: "代謝物", color: Palette.connectionMetabolite) {
                ForEach(master.metabolites) { node(id: $0.id, name: $0.name, color: Palette.connectionMetabolite, isLit: litNodeIDs.contains($0.id), dimmedOpacity: tuningStore.tuning.connectionDimmedNodeOpacity) }
            }
            tier(label: "健康への作用", color: Palette.connectionEffect) {
                ForEach(master.effects) { node(id: $0.id, name: $0.name, color: Palette.connectionEffect, isLit: litNodeIDs.contains($0.id), dimmedOpacity: tuningStore.tuning.connectionDimmedNodeOpacity) }
            }
        }
        // 8: 見本の 1 段目の段の名前が、段の領域の上端から 20px 下にあるのに合わせ、上の段の名前とタイトルの間を詰めすぎないよう 4 の刻みで選んだ
        .padding(.top, 8)
        .backgroundPreferenceValue(ConnectionNodeBoundsKey.self) { anchors in
            GeometryReader { proxy in
                let frames = anchors.mapValues { proxy[$0] }
                Canvas { context, _ in
                    for line in connectionLinesInDrawingOrder(master: master, shownFoodIDs: shownFoodIDs, litNodeIDs: litNodeIDs) {
                        guard let from = frames[line.from], let to = frames[line.to] else {
                            continue
                        }
                        // 線の太さと色は見本の `renderChain` (光る線 2.2px の緑・光らない線 1px の薄い灰) に合わせた
                        context.stroke(connectionLinePath(upperNodeFrame: from, lowerNodeFrame: to), with: .color(line.isLit ? Palette.green : Palette.connectionDimmed), lineWidth: line.isLit ? 2.2 : 1)
                    }
                    // 菌が減る方向の線は増える方向の線の上に重ねる (光る緑の線の下に隠れて見えなくならないため)
                    for line in drawnConnectionDecreaseLines(master: master, shownFoodIDs: shownFoodIDs) {
                        guard let from = frames[line.from], let to = frames[line.to] else {
                            continue
                        }
                        // 太さは光る線 (2.2) より細く光らない線 (1) より太くした
                        context.stroke(connectionLinePath(upperNodeFrame: from, lowerNodeFrame: to), with: .color(Palette.connectionDecrease), style: StrokeStyle(lineWidth: 1.6, dash: Self.decreaseDash))
                    }
                }
            }
        }
    }

    /// 段の名前と、画面の幅で折り返して並べた段の要素。
    private func tier<Nodes: View>(label: String, color: Color, @ViewBuilder nodes: () -> Nodes) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // 段の名前の文字は見本の `renderChain` (10px 太字・段の色) に合わせた
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
            // 6: 見本は 1 段の要素を 1 行に均等に並べていて折り返しの間隔が無いため、要素の高さ 22 に対して詰まって見えない間隔を選んだ
            ConnectionFlowLayout(spacing: 6) {
                nodes()
            }
        }
    }

    /// 菌が減る方向の線と、その先の腸内細菌の枠の破線の刻み。線とその先の菌が同じ印だと分かるよう両方で使う。
    /// 5・4 は 22px の要素の間で途切れが 2 回以上見える長さにした
    private static let decreaseDash: [CGFloat] = [5, 4]

    /// 段の要素 1 つ。見え方は `connectionNodeAppearance` で決め、光っている時は段の色で塗り、菌が減る方向の線の先は減る方向の色の破線の枠と文字で出し、
    /// どちらでもない時は白地に薄い枠で、全体を不透明度 `dimmedOpacity` で薄くして出す。線を描くために位置を `ConnectionNodeBoundsKey` で渡す。
    /// `isDecreased` の既定の false は、菌が減る方向の線の先になるのが腸内細菌の段だけで、ほかの段は渡さないため
    private func node(id: String, name: String, color: Color, isLit: Bool, dimmedOpacity: Double, isDecreased: Bool = false) -> some View {
        let appearance = connectionNodeAppearance(isLit: isLit, isDecreased: isDecreased)
        // 文字の大きさと要素の高さは見本の `renderChain` (文字 10.5px・高さ 22px の角丸) に合わせ、左右の余白は 4 の刻みに寄せた
        return Text(name)
            .font(.system(size: 10.5, weight: isLit ? .bold : .regular))
            .foregroundStyle(nodeTextColor(appearance: appearance))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(isLit ? color : Color(.secondarySystemGroupedBackground)))
            .overlay(nodeBorder(appearance: appearance, tierColor: color))
            .opacity(appearance == .dimmed ? dimmedOpacity : 1)
            .anchorPreference(key: ConnectionNodeBoundsKey.self, value: .bounds) { [id: $0] }
            .accessibilityIdentifier("connection_node_\(id)")
            .accessibilityValue(nodeAccessibilityValue(appearance: appearance))
    }

    /// 段の要素の見え方 `appearance` ごとの文字の色。
    private func nodeTextColor(appearance: ConnectionNodeAppearance) -> Color {
        switch appearance {
        case .lit: Color.white
        case .decreased: Palette.connectionDecrease
        case .dimmed: Color.secondary
        }
    }

    /// 段の要素の見え方 `appearance` ごとの枠。光っている時は段の色 `tierColor`、菌が減る方向の線の先は減る方向の色の破線にする。
    private func nodeBorder(appearance: ConnectionNodeAppearance, tierColor: Color) -> some View {
        switch appearance {
        case .lit: Capsule().stroke(tierColor, style: StrokeStyle(lineWidth: 1))
        case .decreased: Capsule().stroke(Palette.connectionDecrease, style: StrokeStyle(lineWidth: 1, dash: Self.decreaseDash))
        case .dimmed: Capsule().stroke(Palette.connectionDimmed, style: StrokeStyle(lineWidth: 1))
        }
    }

    /// 段の要素の見え方 `appearance` ごとの読み上げの値。UI テストもこの値で見え方を確かめる。
    private func nodeAccessibilityValue(appearance: ConnectionNodeAppearance) -> String {
        switch appearance {
        case .lit: "光っている"
        case .decreased: "減る方向"
        case .dimmed: "薄い"
        }
    }

    /// 選んでいる食材の可食部 100 g あたりの食物繊維の量のカード。
    private func fiberCard(food: Food) -> some View {
        // 文字の大きさ・余白・角丸は見本の `.card` と `.food` (見出し 12.5px・項目 13px・値 14px、余白 上下 10px・左右 14px、角丸 14px) に合わせ、余白は 4 の刻みに寄せた
        VStack(alignment: .leading, spacing: 4) {
            // 100 g: 成分表の値 (`Food.fiberGramsPer100g`) が可食部 100 g あたりのため
            Text("\(food.name) 100 g あたり")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text("食物繊維")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer()
                Text("\(food.fiberGramsPer100g, format: .number.precision(.fractionLength(1))) g")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.green)
            }
            // 種類ごとの量は成分表に値のある種類だけ並べる。食材ごとに光る道筋が違う理由を、種類ごとの量で見せるため (issue #123)
            ForEach(
                [("水溶性", food.solubleFiberGramsPer100g), ("不溶性", food.insolubleFiberGramsPer100g), ("難消化でんぷん", food.resistantStarchGramsPer100g)]
                    .compactMap { name, grams in grams.map { (name: name, grams: $0) } },
                id: \.name
            ) { fiberType in
                HStack(alignment: .firstTextBaseline) {
                    Text(fiberType.name)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    Text("\(fiberType.grams, format: .number.precision(.fractionLength(1))) g")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("connection_fiber_card")
    }

    /// 選んでいる食材の菌が減る方向の線の先の腸内細菌 `bacteria` を、研究で報告された一般的な傾向として紹介するカード。
    /// 利用者本人の腸がどうなるかは書かず、菌の個数も出さない (issue #123・#121。リポジトリの CLAUDE.md の「判断の根拠」の表現の制約)
    private func decreaseCard(bacteria: [Bacterium]) -> some View {
        // 見出し (12.5)・項目 (13)・余白・角丸は食物繊維のカード (`fiberCard`) に、説明の 1 行 (11) は集めた菌のカードの説明の 1 行にそろえた
        VStack(alignment: .leading, spacing: 4) {
            Text("菌が減る方向の報告")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.connectionDecrease)
            Text(bacteria.map(\.name).joined(separator: "・"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)
            Text("研究では この食べ物を多く含む食事のあとに これらの菌が減ったと報告されています")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("connection_decrease_card")
    }
}

/// つながりの画面の段の間の線の形を返す。上の段の要素の枠 `upperNodeFrame` の下の辺の真ん中から、下の段の要素の枠 `lowerNodeFrame` の上の辺の真ん中へ、縦に膨らむ曲線で結ぶ。
func connectionLinePath(upperNodeFrame: CGRect, lowerNodeFrame: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: upperNodeFrame.midX, y: upperNodeFrame.maxY))
    path.addCurve(
        to: CGPoint(x: lowerNodeFrame.midX, y: lowerNodeFrame.minY),
        control1: CGPoint(x: upperNodeFrame.midX, y: (upperNodeFrame.maxY + lowerNodeFrame.minY) / 2),
        control2: CGPoint(x: lowerNodeFrame.midX, y: (upperNodeFrame.maxY + lowerNodeFrame.minY) / 2)
    )
    return path
}

extension Palette {
    /// つながりの栄養素の段の色。見本の `ROWS` の値
    static let connectionNutrient = Color(hex: 0x6AA84F)
    /// つながりの腸内細菌の段の色。見本の `ROWS` の値
    static let connectionBacterium = Color(hex: 0xE0913A)
    /// つながりの代謝物の段の色。見本の `ROWS` の値
    static let connectionMetabolite = Color(hex: 0x7A68C9)
    /// つながりの健康への作用の段の色。見本の `ROWS` の値
    static let connectionEffect = Color(hex: 0x2F97A8)
    /// つながりの光っていない要素の枠と線の色。見本の `renderChain` の値
    static let connectionDimmed = Color(hex: 0xDEDBD0)
    /// つながりの菌が減る方向の線と、その先の腸内細菌の枠と文字の色。見本に減る方向が無いため、段の色 (緑・橙・紫・青緑) のどれとも色相が離れ、白地の 11px の文字でも読める濃さの赤茶を選んだ
    static let connectionDecrease = Color(hex: 0xB0503C)
}

/// つながりの段の要素の位置。キーは要素の ID (段をまたいで重ならない)、値は要素の枠。段の間の線を描くために集める。
struct ConnectionNodeBoundsKey: PreferenceKey {
    /// 要素が 1 つも無い時の値
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    /// 段ごとに集めた要素の位置を 1 つにまとめる。ID は重ならないため、重なった時は後の値を使う
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, next in next }
    }
}

/// 要素を横に並べ、幅に収まらない時は次の行へ折り返す並べ方。各行は幅の中で真ん中にそろえる (見本が段の要素を真ん中寄せで並べているため)。
struct ConnectionFlowLayout: Layout {
    /// 要素の間と行の間の間隔
    var spacing: CGFloat

    /// 幅 `proposal.width` で折り返した時の全体の大きさを返す。
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let placed = flowLayoutFrames(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width ?? .infinity, spacing: spacing)
        return CGSize(
            width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? placed.map(\.maxX).max() ?? 0,
            height: placed.map(\.maxY).max() ?? 0
        )
    }

    /// 各要素を `bounds` の中の折り返した位置に置く。
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, flowLayoutFrames(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: bounds.width, spacing: spacing)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

/// 大きさ `sizes` の要素を横に並べ、幅 `width` に収まらない時は次の行へ折り返し、各行を幅の中で真ん中にそろえた時の、各要素の枠を `sizes` の順に返す。
/// 要素の間と行の間は `spacing` 空ける。1 つで幅を超える要素は、幅を `width` に縮めてその要素だけの行に置く (成分表の食材の名前は 55 文字まであり、縮めずに置くと画面の外へはみ出すため。縮めた幅を提案された文字は 1 行に切り詰める)。
/// `width` が無限の時は真ん中が無いため、各行を左端から並べる。
nonisolated func flowLayoutFrames(sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
    var rows: [[CGSize]] = [[]]
    for size in sizes.map({ CGSize(width: min($0.width, width), height: $0.height) }) {
        if !rows[rows.count - 1].isEmpty, rows[rows.count - 1].reduce(0, { $0 + $1.width + spacing }) + size.width > width {
            rows.append([])
        }
        rows[rows.count - 1].append(size)
    }
    var result: [CGRect] = []
    var y: CGFloat = 0
    for row in rows where !row.isEmpty {
        var x = width.isFinite ? max(0, (width - row.reduce(0, { $0 + $1.width }) - spacing * CGFloat(row.count - 1)) / 2) : 0
        for size in row {
            result.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
        }
        y += (row.map(\.height).max() ?? 0) + spacing
    }
    return result
}

#Preview {
    // Preview は端末の保存データに触れないよう、保存しない入れ物を使う (`.claude/rules/swiftdata.md`)
    ConnectionScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
