import Observation
import SwiftUI

/// どの形のうんちでも降らせる絵文字
let stoolRainPoopEmoji = "💩"

/// うんちの形 `form` ごとに、💩 と一緒に降らせる絵文字を返す (owner の指定。issue #154)
func stoolRainFormEmoji(form: StoolForm) -> String {
    switch form {
    case .pellets: "🪨"
    case .hard: "💎"
    case .banana: "🍌"
    case .soft: "🫧"
    case .watery: "💦"
    }
}

/// 絵文字の雨で降らせる `count` 個の絵文字を返す。形 `form` があれば 💩 と形の絵文字を交互に、無い時 (フォローした人が形を知らせていない時) は 💩 だけにする。
/// 視差効果を減らす設定 (`isReduceMotionEnabled`) の時は降らせないため空を返す
func stoolRainEmojis(form: StoolForm?, count: Int, isReduceMotionEnabled: Bool) -> [String] {
    guard !isReduceMotionEnabled else { return [] }
    return (0..<max(count, 0)).map { index in
        guard let form, !index.isMultiple(of: 2) else { return stoolRainPoopEmoji }
        return stoolRainFormEmoji(form: form)
    }
}

/// `emojis` に出てくる絵文字の種類を、最初に出てきた順に 1 つずつつないだ文字を返す (例: 「💩🍌」)。読み上げと UI テストが降っている絵文字を確かめるため
func stoolRainEmojiKinds(emojis: [String]) -> String {
    emojis.reduce(into: [String]()) { kinds, emoji in
        if !kinds.contains(emoji) { kinds.append(emoji) }
    }.joined()
}

/// 降らせる絵文字 1 つの、横の位置・降り始めるまでの秒数・落ちる秒数・大きさ。
struct StoolRainDrop: Identifiable, Equatable {
    /// 絵文字の並びの中の番号
    var id: Int
    /// 絵文字
    var emoji: String
    /// 画面の幅に対する横の位置 (0〜1)
    var horizontalPosition: Double
    /// 雨が始まってから、この絵文字が降り始めるまでの秒数
    var delaySeconds: Double
    /// 画面の上から下まで落ちる秒数
    var fallSeconds: Double
    /// 絵文字の大きさ (pt)
    var size: Double
}

/// `emojis` のそれぞれを、`seconds` 秒の間に降り終わるように散らした降り方を返す。散らし方は `generator` で決める (テストは決まった乱数を渡す)
func stoolRainDrops(emojis: [String], seconds: Double, generator: inout some RandomNumberGenerator) -> [StoolRainDrop] {
    emojis.enumerated().map { index, emoji in
        // 0〜40%: 降り始めを雨の前半に散らし、一度に全部が落ちて見えないようにするため。後半に始めると落ち切る前に雨が終わる
        let delaySeconds = Double.random(in: 0...(seconds * 0.4), using: &generator)
        return StoolRainDrop(
            id: index,
            emoji: emoji,
            horizontalPosition: Double.random(in: 0...1, using: &generator),
            delaySeconds: delaySeconds,
            // 残りの秒数の 70〜100%: 落ちる速さに差をつけて雨らしく見せ、雨の秒数の内に落ち切るため
            fallSeconds: (seconds - delaySeconds) * Double.random(in: 0.7...1, using: &generator),
            // 24〜40pt: 本文の文字 (15pt) より大きく絵文字の形が見え、画面の幅 (約 375pt) に 100 個を降らせても画面を覆い隠さない大きさ
            size: Double.random(in: 24...40, using: &generator))
    }
}

/// 降らせている絵文字の雨 1 回分。
struct StoolRain: Identifiable, Equatable {
    /// 雨ごとに違う ID。続けて降らせた時に、前の雨の終わりで後の雨を消さないため
    var id: UUID
    /// 💩 と一緒に降らせる形。nil の時は 💩 だけを降らせる
    var form: StoolForm?
}

/// うんちを記録した時と、フォローした人のうんちの知らせが届いた時に降らせる、絵文字の雨を 1 つずつ持つもの (issue #154)。
@Observable final class StoolRainCenter {
    /// 今降らせている雨。降らせていない時は nil
    private(set) var rain: StoolRain?
    /// 最後に降らせ始めた雨。降り終わった後も持つ
    private(set) var lastStartedRain: StoolRain?
    /// 降らせ始めた回数
    private(set) var startedRainCount = 0

    /// 形 `form` の雨を降らせる。降らせている途中なら、新しい雨に置き換える
    func start(form: StoolForm?) {
        rain = StoolRain(id: UUID(), form: form)
        lastStartedRain = rain
        startedRainCount += 1
    }

    /// `rainID` の雨を降らせていれば止める。別の雨を降らせている時は何もしない (前の雨の終わりで後の雨を止めないため)
    func finish(rainID: StoolRain.ID) {
        if rain?.id == rainID {
            rain = nil
        }
    }
}

/// 画面の上から絵文字を降らせる重ね。押した操作は下の画面に通す。降り終わると `onFinish` を呼ぶ。
struct StoolRainOverlay: View {
    /// 降らせる雨
    let rain: StoolRain
    /// 降らせる絵文字の数 (調整値)
    let emojiCount: Int
    /// 降る秒数 (調整値)
    let seconds: Double
    /// 降り終わった時に呼ぶ
    let onFinish: () -> Void

    /// 視差効果を減らす設定。入っている時は降らせない
    @Environment(\.accessibilityReduceMotion) private var isReduceMotionEnabled
    /// 降らせる絵文字の降り方。雨が始まった時に散らす
    @State private var drops: [StoolRainDrop] = []

    /// 画面の全体に散らした絵文字
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(drops) { drop in
                    StoolRainDropView(drop: drop, screenSize: proxy.size)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // 読み上げと UI テストには、画面の隅の小さな要素で降っていることを伝える。画面の全体を 1 つの要素にすると、下の画面の要素が押せない要素として扱われるため
        .overlay(alignment: .topLeading) {
            if !drops.isEmpty {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("うんちの絵文字が降っています")
                    // 降らせている絵文字の種類 (💩 と形の絵文字) を降らせる順に 1 つずつ。UI テストが形ごとの絵文字を確かめるため
                    .accessibilityValue(stoolRainEmojiKinds(emojis: drops.map(\.emoji)))
                    .accessibilityIdentifier("stool_rain")
            }
        }
        .task(id: rain.id) {
            var generator = SystemRandomNumberGenerator()
            drops = stoolRainDrops(
                emojis: stoolRainEmojis(form: rain.form, count: emojiCount, isReduceMotionEnabled: isReduceMotionEnabled), seconds: seconds,
                generator: &generator)
            guard !drops.isEmpty else {
                onFinish()
                return
            }
            // 取り消された時 (次の雨に置き換えた時) は止めない: 次の雨は別の ID で自分の終わりに止める
            guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return }
            onFinish()
        }
    }
}

/// 降らせる絵文字 1 つ。画面の上の外 (絵文字の大きさ分) に出て、降り始めの秒数の後に下の外まで落ちる。
private struct StoolRainDropView: View {
    /// 降り方
    let drop: StoolRainDrop
    /// 降らせる画面の大きさ
    let screenSize: CGSize

    /// 落とし始めたか。画面に出た後に入れる (出した時の位置から落ちる位置へ動かすため)
    @State private var isFalling = false

    /// 横の位置に置いた絵文字
    var body: some View {
        Text(drop.emoji)
            .font(.system(size: drop.size))
            .position(x: drop.horizontalPosition * screenSize.width, y: isFalling ? screenSize.height + drop.size : -drop.size)
            .onAppear {
                withAnimation(.linear(duration: drop.fallSeconds).delay(drop.delaySeconds)) {
                    isFalling = true
                }
            }
    }
}
