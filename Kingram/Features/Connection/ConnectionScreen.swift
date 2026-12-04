import SwiftUI

/// つながりの画面。食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用 の 5 段を上から並べて線でつなぎ、
/// 選んだ食材から線をたどって届く要素と線だけを光らせる。段の中は画面の幅で折り返し、5 段が画面に収まらない時は縦にスクロールする。
struct ConnectionScreen: View {
    /// 5 段に並べる同梱のデータ
    var master: Master = .bundled
    /// 選んでいる食材。まだ選んでいない時は nil で、同梱のデータの先頭の食材を選んでいるものとして出す (見本が先頭のごぼうを選んだ状態のため)
    @State private var selectedFoodID: Food.ID?

    /// 画面のタイトルと選んでいる食材の名前、5 段のつながり、選んでいる食材の食物繊維の量
    var body: some View {
        let selectedFood = master.foods.first { $0.id == selectedFoodID } ?? master.foods.first
        VStack(spacing: 0) {
            // 文字の大きさ・余白は見本の `.bar` (タイトル 17px 太字・右の補足 12px、余白 上 16px・左右 18px・下 10px) に合わせ、余白は 4 の刻みに寄せた
            HStack(alignment: .firstTextBaseline) {
                Text(AppTab.connection.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("screen_title_\(AppTab.connection.id)")
                Spacer()
                // 同梱のデータに食材が 1 つも無い時は、選んでいる食材が無いため名前を出さない
                Text(selectedFood?.name ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
                    .accessibilityIdentifier("connection_selected_food_name")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    chain(litNodeIDs: selectedFood.map { reachableConnectionNodeIDs(foodID: $0.id, master: master) } ?? [], shownFoodID: selectedFood?.id)
                    if let selectedFood {
                        fiberCard(food: selectedFood)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(Palette.background)
    }

    /// 5 段の要素と段の間の線。`litNodeIDs` に入る要素と、`litNodeIDs` に入る要素から出る線を光らせる。
    /// 食材の段は、選んでいる食材 `shownFoodID` (まだ選んでいない時は先頭の食材) から出る線だけを描く (41 品目の線がほかの食材の上に重なって道筋が読めなくなるため)。
    private func chain(litNodeIDs: Set<String>, shownFoodID: Food.ID?) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            tier(label: "食材", color: Palette.green) {
                ForEach(master.foods) { food in
                    Button {
                        self.selectedFoodID = food.id
                    } label: {
                        node(id: food.id, name: food.name, color: Palette.green, isLit: litNodeIDs.contains(food.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("connection_food_\(food.id)")
                    .accessibilityAddTraits(food.id == shownFoodID ? .isSelected : [])
                }
            }
            tier(label: "栄養素", color: Palette.connectionNutrient) {
                ForEach(master.nutrients) { node(id: $0.id, name: $0.name, color: Palette.connectionNutrient, isLit: litNodeIDs.contains($0.id)) }
            }
            tier(label: "腸内細菌", color: Palette.connectionBacterium) {
                ForEach(master.bacteria) { node(id: $0.id, name: $0.name, color: Palette.connectionBacterium, isLit: litNodeIDs.contains($0.id)) }
            }
            tier(label: "代謝物", color: Palette.connectionMetabolite) {
                ForEach(master.metabolites) { node(id: $0.id, name: $0.name, color: Palette.connectionMetabolite, isLit: litNodeIDs.contains($0.id)) }
            }
            tier(label: "健康への作用", color: Palette.connectionEffect) {
                ForEach(master.effects) { node(id: $0.id, name: $0.name, color: Palette.connectionEffect, isLit: litNodeIDs.contains($0.id)) }
            }
        }
        // 8: 見本の 1 段目の段の名前が、段の領域の上端から 20px 下にあるのに合わせ、上の段の名前とタイトルの間を詰めすぎないよう 4 の刻みで選んだ
        .padding(.top, 8)
        .backgroundPreferenceValue(ConnectionNodeBoundsKey.self) { anchors in
            GeometryReader { proxy in
                let frames = anchors.mapValues { proxy[$0] }
                let lines = drawnConnectionLines(master: master, shownFoodID: shownFoodID)
                Canvas { context, _ in
                    // 光らない線を先に描き、光る線を上に重ねる
                    for isLit in [false, true] {
                        for line in lines where litNodeIDs.contains(line.from) == isLit {
                            guard let from = frames[line.from], let to = frames[line.to] else {
                                continue
                            }
                            var path = Path()
                            path.move(to: CGPoint(x: from.midX, y: from.maxY))
                            path.addCurve(
                                to: CGPoint(x: to.midX, y: to.minY),
                                control1: CGPoint(x: from.midX, y: (from.maxY + to.minY) / 2),
                                control2: CGPoint(x: to.midX, y: (from.maxY + to.minY) / 2)
                            )
                            // 線の太さと色は見本の `renderChain` (光る線 2.2px の緑・光らない線 1px の薄い灰) に合わせた
                            context.stroke(path, with: .color(isLit ? Palette.green : Palette.connectionDimmed), lineWidth: isLit ? 2.2 : 1)
                        }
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

    /// 段の要素 1 つ。光っている時は段の色で塗り、光っていない時は白地に薄い枠で出す。線を描くために位置を `ConnectionNodeBoundsKey` で渡す。
    private func node(id: String, name: String, color: Color, isLit: Bool) -> some View {
        // 文字の大きさと要素の高さは見本の `renderChain` (文字 10.5px・高さ 22px の角丸) に合わせ、左右の余白は 4 の刻みに寄せた
        Text(name)
            .font(.system(size: 10.5, weight: isLit ? .bold : .regular))
            .foregroundStyle(isLit ? Color.white : Palette.sub)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(isLit ? color : Palette.card))
            .overlay(Capsule().stroke(isLit ? color : Palette.connectionDimmed))
            .anchorPreference(key: ConnectionNodeBoundsKey.self, value: .bounds) { [id: $0] }
            .accessibilityIdentifier("connection_node_\(id)")
            .accessibilityValue(isLit ? "光っている" : "")
    }

    /// 選んでいる食材の可食部 100 g あたりの食物繊維の量のカード。
    private func fiberCard(food: Food) -> some View {
        // 文字の大きさ・余白・角丸は見本の `.card` と `.food` (見出し 12.5px・項目 13px・値 14px、余白 上下 10px・左右 14px、角丸 14px) に合わせ、余白は 4 の刻みに寄せた
        VStack(alignment: .leading, spacing: 4) {
            // 100 g: 成分表の値 (`Food.fiberGramsPer100g`) が可食部 100 g あたりのため
            Text("\(food.name) 100 g あたり")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.sub)
            HStack(alignment: .firstTextBaseline) {
                Text("食物繊維")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(food.fiberGramsPer100g, format: .number.precision(.fractionLength(1))) g")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.green)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("connection_fiber_card")
    }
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
/// 要素の間と行の間は `spacing` 空ける。1 つで幅を超える要素は、その要素だけの行に置く。`width` が無限の時は真ん中が無いため、各行を左端から並べる。
nonisolated func flowLayoutFrames(sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
    var rows: [[CGSize]] = [[]]
    for size in sizes {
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
    ConnectionScreen()
}
