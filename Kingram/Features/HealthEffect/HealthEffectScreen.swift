import SwiftData
import SwiftUI

/// 健康への作用の画面。同梱のデータの領域を並べ、領域ごとに菌の一般的な働きの紹介と、関わる菌を今週 (`oneWeekInterval(now:calendar:)`) どれだけ集めたかの棒を出す。領域を押すと、菌ごとの多さの棒と、その菌につながる今週食べたものを開く。
/// 菌の個数は数字で出さない (issue #121)。
struct HealthEffectScreen: View {
    /// 領域と、菌から領域への線を持つ同梱のデータ
    var master: Master = .bundled
    /// 集めた菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 端末に保存した食べたもの
    @Query private var meals: [MealRecord]
    /// 端末に保存したうんち
    @Query private var stools: [StoolRecord]
    /// 「今週」の末尾の日を決める時刻。画面を開いたまま日をまたいだ時と、アプリが前に戻った時に今の時刻へ更新し、記録が変わらなくても今週の期間を今日に合わせる
    @State private var now: Date = .now
    /// 内訳を開いている領域の ID。見比べられるように、同時にいくつでも開ける
    @State private var openedEffectIDs: Set<Effect.ID> = []
    /// アプリが前にあるか。前に戻った時に `now` を更新するために見る
    @Environment(\.scenePhase) private var scenePhase

    /// 領域の一覧と、棒の見方の注記。画面の名前はつながりのタブのナビゲーションバー (`ConnectionTabScreen`) が出す
    var body: some View {
        let interval = oneWeekInterval(now: now, calendar: .current)
        // 1 度しか書いていないが、ForEach の各行の中に畳むと 10 行ぶん同じ集計をやり直すため、行を作る前に 1 回だけ求めて持つ
        let collected = collectedBacteria(meals: meals, stools: stools, interval: interval, master: master, tuning: tuningStore.tuning)
        let weekEatenFoodIDs = eatenFoodIDs(meals: meals, interval: interval, master: master)
        let effectBacteriumCountsByEffect = master.effects.map { effectBacteriumCounts(effect: $0, collected: collected, master: master) }
        // 領域の棒の長さの基準 (今週最も多く集めた領域の合計)
        // 同梱のデータに領域が無い時の 0 は、bacteriumAmountFraction が割り算をせず棒を塗らない値
        let maxEffectCount = effectBacteriumCountsByEffect.map { $0.map(\.count).reduce(0, +) }.max() ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 棒がどの期間のものかを、一覧の上に出す
                Text("今週集めた菌")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .padding(.horizontal, 4)
                // 余白・角丸は見本の `.card` (余白 上下 10px・左右 14px、角丸 14px) に合わせ、余白は 4 の刻みに寄せた
                VStack(spacing: 0) {
                    ForEach(Array(master.effects.enumerated()), id: \.element.id) { index, effect in
                        if index > 0 {
                            Rectangle().fill(Color(.separator)).frame(height: 1)
                        }
                        effectRow(
                            effect: effect,
                            bacteriumCounts: effectBacteriumCountsByEffect[index],
                            maxEffectCount: maxEffectCount,
                            weekEatenFoodIDs: weekEatenFoodIDs
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                // 見本の欄外の注記 (健康への作用は一般的な働きの紹介・菌の多さは見せ方上のもの) を、画面の文言の制約 (`documents/PROJECT.md` の「表現の制約」) のために画面にも置く
                Text("菌の一般的な働きの紹介です\n棒の長さは記録から決めた多さで 腸の中の実際の菌の量ではありません")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    // 4: 一覧のカードの角丸 14 の内側から文字が始まって見えるよう、カードの左端から少しだけ下げた
                    .padding(.horizontal, 4)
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
    }

    /// 領域 1 つ。領域の名前、菌の一般的な働きの紹介、右端に関わる菌の数の合計の棒 (最も多い領域の合計 `maxEffectCount` を満たした長さ) を出し、
    /// 押すと下に菌ごとの内訳 `bacteriumCounts` を開く。もう一度押すと閉じる。
    private func effectRow(effect: Effect, bacteriumCounts: [(bacterium: Bacterium, count: Int)], maxEffectCount: Int, weekEatenFoodIDs: Set<Food.ID>) -> some View {
        let isOpened = openedEffectIDs.contains(effect.id)
        // 内訳の棒の長さの基準 (この領域で最も多く集めた菌)
        // 関わる菌が無い領域の 0 は、bacteriumAmountFraction が割り算をせず棒を塗らない値
        let maxBacteriumCount = bacteriumCounts.map(\.count).max() ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                openedEffectIDs.formSymmetricDifference([effect.id])
            } label: {
                // 列の幅と文字の大きさは見本の `.fx` (名前の列 90px・名前 12px 太字・紹介 11px、余白 上下 6px) に合わせ、余白は 4 の刻みに寄せた
                HStack(alignment: .center, spacing: 8) {
                    Text(effect.name)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .frame(width: 90, alignment: .leading)
                    Text(effect.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // 40pt: 「〜匹」の数を出していた幅 (3 桁と単位) に近く、紹介の列を狭めずに長さを見比べられる幅
                    BacteriumAmountBar(fraction: bacteriumAmountFraction(count: bacteriumCounts.map(\.count).reduce(0, +), maxCount: maxEffectCount), color: Palette.collectedBacteria)
                        .frame(width: 40)
                    Image(systemName: isOpened ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(effect.name) \(effect.summary)"))
            .accessibilityValue(isOpened ? "内訳を開いている" : "内訳を閉じている")
            .accessibilityIdentifier("health_effect_row_\(effect.id)")
            if isOpened {
                // 見本に無い部分のため、行の間は領域の行の上下の余白と同じ 8、字下げと下の余白は領域の行との親子の差が分かる 12 にした (どちらも 4 の刻み)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(bacteriumCounts, id: \.bacterium.id) { row in
                        bacteriumRow(
                            effect: effect,
                            bacterium: row.bacterium,
                            count: row.count,
                            maxCount: maxBacteriumCount,
                            foods: eatenFoodsLinkedToBacterium(bacterium: row.bacterium, eatenFoodIDs: weekEatenFoodIDs, master: master)
                        )
                    }
                }
                .padding(.leading, 12)
                .padding(.bottom, 12)
            }
        }
    }

    /// 領域 `effect` の内訳の菌 1 つ。菌の名前と、集めた数 `count` の棒 (内訳で最も多い菌の数 `maxCount` を満たした長さ)、下に今週食べたもののうちこの菌につながる食材 `foods` を出す。
    /// 数は数字で出さず、今週集めていない菌 (`count` が 0) は「まだいません」と出す (棒の溝だけでは、少ないのか いないのかを見分けにくいため)
    private func bacteriumRow(effect: Effect, bacterium: Bacterium, count: Int, maxCount: Int, foods: [Food]) -> some View {
        // 文字の大きさは領域の行 (名前 12・紹介 11) にそろえた
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(bacterium.name)
                    .foregroundStyle(Color.primary)
                Spacer()
                if count > 0 {
                    // 40pt: 領域の行の棒と同じ幅にし、右端の棒の列をそろえる
                    BacteriumAmountBar(fraction: bacteriumAmountFraction(count: count, maxCount: maxCount), color: bacteriumColor(colorHex: bacterium.colorHex))
                        .frame(width: 40)
                } else {
                    Text("まだいません")
                        .foregroundStyle(Color.secondary)
                }
            }
            .font(.system(size: 12))
            Text(foods.isEmpty ? "つながる食べ物は 今週はまだ食べていません" : "今週食べたもの: \(foods.map(\.name).joined(separator: "・"))")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("health_effect_bacterium_\(effect.id)_\(bacterium.id)")
    }
}

#Preview {
    // Preview は端末の保存データに触れないよう、保存しない入れ物を使う (`.claude/rules/swiftdata.md`)
    HealthEffectScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
