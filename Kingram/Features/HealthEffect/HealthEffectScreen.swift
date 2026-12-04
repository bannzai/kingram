import SwiftData
import SwiftUI

/// 健康への作用の画面。同梱のデータの領域を並べ、領域ごとに菌の一般的な働きの紹介と、関わる菌を今週 (`oneWeekInterval(now:calendar:)`) いくつ集めたかを出す。
/// 研究中の領域は数を出さず「研究中」の印だけを出す。
struct HealthEffectScreen: View {
    /// 領域と、菌から領域への線を持つ同梱のデータ
    var master: Master = .bundled
    /// 集めた菌の数の計算に使う調整値
    @Environment(TuningStore.self) private var tuningStore
    /// 端末に保存した食べたもの
    @Query private var meals: [MealRecord]
    /// 端末に保存したお通じ
    @Query private var stools: [StoolRecord]
    /// 「今週」の末尾の日を決める時刻。画面を開いたまま日をまたいだ時と、アプリが前に戻った時に今の時刻へ更新し、記録が変わらなくても今週の期間を今日に合わせる
    @State private var now: Date = .now
    /// アプリが前にあるか。前に戻った時に `now` を更新するために見る
    @Environment(\.scenePhase) private var scenePhase

    /// 画面のタイトル、領域の一覧、数の見方の注記
    var body: some View {
        // 1 度しか書いていないが、ForEach の各行の中に畳むと 10 行ぶん同じ集計をやり直すため、行を作る前に 1 回だけ求めて持つ
        let countsByEffect = bacteriaCountsByEffect(
            collected: collectedBacteria(
                meals: meals,
                stools: stools,
                interval: oneWeekInterval(now: now, calendar: .current),
                master: master,
                tuning: tuningStore.tuning
            ),
            master: master
        )
        VStack(spacing: 0) {
            // 文字の大きさ・余白は見本の `.bar` (タイトル 17px 太字・右の補足 12px、余白 上 16px・左右 18px・下 10px) に合わせ、余白は 4 の刻みに寄せた
            HStack(alignment: .firstTextBaseline) {
                Text(AppTab.healthEffect.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("screen_title_\(AppTab.healthEffect.id)")
                Spacer()
                Text("今週")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 余白・角丸は見本の `.card` (余白 上下 10px・左右 14px、角丸 14px) に合わせ、余白は 4 の刻みに寄せた
                    VStack(spacing: 0) {
                        ForEach(Array(master.effects.enumerated()), id: \.element.id) { index, effect in
                            if index > 0 {
                                Rectangle().fill(Palette.line).frame(height: 1)
                            }
                            row(effect: effect, count: displayedBacteriaCount(effect: effect, bacteriaCountsByEffect: countsByEffect))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line))
                    // 見本の欄外の注記 (健康への作用は一般的な働きの紹介・匹は見せ方上の数) を、画面の文言の制約 (`documents/PROJECT.md` の「表現の制約」) のために画面にも置く
                    Text("菌の一般的な働きの紹介です\n匹は記録から決めた数で 腸の中の実際の数ではありません")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.sub)
                        // 4: 一覧のカードの角丸 14 の内側から文字が始まって見えるよう、カードの左端から少しだけ下げた
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(Palette.background)
        // 日付が変わった時 (0 時を過ぎた時・時計やタイムゾーンを変えた時) に iOS が送る通知
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            now = .now
        }
        .onChange(of: scenePhase) { _, phase in
            now = weekReferenceDateAfterScenePhaseChange(current: now, scenePhase: phase, now: .now)
        }
    }

    /// 領域 1 行。領域の名前、菌の一般的な働きの紹介、右端に `count` 匹。`count` が nil の時 (研究中の領域) は数の代わりに「研究中」の印を出す。
    private func row(effect: Effect, count: Int?) -> some View {
        // 列の幅と文字の大きさは見本の `.fx` (名前の列 90px・名前 12px 太字・紹介 11px、余白 上下 6px) に合わせ、余白は 4 の刻みに寄せた
        HStack(alignment: .center, spacing: 8) {
            Text(effect.name)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .frame(width: 90, alignment: .leading)
            Text(effect.summary)
                .font(.system(size: 11))
                .foregroundStyle(Palette.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let count {
                Text("\(count) 匹")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("health_effect_count_\(effect.id)")
            } else {
                // 印の文字・余白・色は見本の `.tag.study` (10px 太字、余白 上下 1px・左右 7px) に合わせた
                Text("研究中")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.sub)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Palette.underStudyTag, in: Capsule())
                    .accessibilityIdentifier("health_effect_under_study_\(effect.id)")
            }
        }
        .padding(.vertical, 8)
    }
}

extension Palette {
    /// 健康への作用の「研究中」の印の地の色。見本の `.tag.study` の値
    static let underStudyTag = Color(hex: 0xEBE8DE)
}

#Preview {
    // Preview は端末の保存データに触れないよう、保存しない入れ物を使う (`.claude/rules/swiftdata.md`)
    HealthEffectScreen()
        .environment(try! TuningStore())
        .modelContainer(try! makeModelContainer(isStoredInMemoryOnly: true))
}
