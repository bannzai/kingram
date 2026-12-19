#if DEBUG
    import SwiftUI

    /// App Store のスクリーンショットの 1 枚。上に見出しと説明、下に端末の枠に入れたアプリの画面 `screen` を置く
    /// (appstore-screenshot-builder skill の「背景 + キャッチコピー + 端末の枠 + アプリの画面」の形)。
    /// アプリの画面は端末の画面と同じ大きさで並べてから縮め、端末の枠の下の端は画面の外に出す。
    /// UI テスト (`AppStoreScreenshotTests`) が起動引数 `-appStoreScreenshot <タブ>` で開き、DEBUG ビルドだけに入る
    struct AppStoreScreenshotPage<Screen: View>: View {
        /// 写すタブ。見出しと説明をここから決める
        let tab: AppTab
        /// 端末の枠に入れるアプリの画面
        @ViewBuilder let screen: () -> Screen

        /// 端末の枠を縮める割合。見出しと説明の下に、枠の 9 割ほどが画面に収まる大きさにした
        private let frameScale: CGFloat = 0.8
        /// 端末の枠の太さ
        private let bezelWidth: CGFloat = 14
        /// 枠の内側の画面の角丸。6.9 インチの iPhone の画面の角に近づけた
        private let screenCornerRadius: CGFloat = 56
        /// 枠の内側の上の、ステータスバーと Dynamic Island の分の高さ
        private let statusBarHeight: CGFloat = 54

        var body: some View {
            GeometryReader { proxy in
                let screenSize = proxy.size
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        Text(copy.title)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(Color.primary)
                        Text(copy.subtitle)
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(Color.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    // 端末の枠が高さを先に取り、見出しが 1 行に縮められて「…」で切れたため (CI の run 50227356599 の画像)、見出しと説明の高さを中身に合わせる
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 64)
                    deviceFrame(screenSize: screenSize)
                }
                .frame(width: screenSize.width, height: screenSize.height, alignment: .top)
            }
            .background(Color(.systemGroupedBackground))
            .ignoresSafeArea()
            .preferredColorScheme(.light)
            // 端末の枠の外に Simulator の時刻と電波の表示が出て、枠の中の画面と重なって見えるため
            .statusBarHidden(true)
        }

        /// 端末の画面と同じ大きさのアプリの画面を黒い枠に入れ、`frameScale` に縮めたもの。上の端をそろえて縮め、縮めた後の大きさの場所を取る
        private func deviceFrame(screenSize: CGSize) -> some View {
            ZStack(alignment: .top) {
                screen()
                    .safeAreaPadding(.top, statusBarHeight)
                Capsule()
                    .fill(Color.black)
                    .frame(width: 126, height: 37)
                    .padding(.top, 11)
            }
            .frame(width: screenSize.width, height: screenSize.height)
            .background(Color(.systemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: screenCornerRadius, style: .continuous))
            .padding(bezelWidth)
            .background(Color.black, in: RoundedRectangle(cornerRadius: screenCornerRadius + bezelWidth, style: .continuous))
            .scaleEffect(frameScale, anchor: .top)
            .frame(
                width: (screenSize.width + bezelWidth * 2) * frameScale,
                height: (screenSize.height + bezelWidth * 2) * frameScale,
                alignment: .top)
        }

        /// タブごとの見出しと説明。`documents/PROJECT.md` の「表現の制約」に従い、利用者本人への効果と腸の状態の測定を書かない
        private var copy: (title: String, subtitle: String) {
            switch tab {
            case .record: ("食べたものとうんちを\n1 画面で記録", "歩いた時間とその日の実感もいっしょに")
            case .connection: ("食べた繊維と菌の\nつながりを眺める", "人での試験で報告された菌を線で結ぶ")
            case .bacteria: ("記録するたびに\n菌のキャラクターが集まる", "うんちがあると一部が旅立つ")
            case .review: ("1 週間の記録を\n日ごとにふりかえる", "食物繊維と歩いた時間とうんちを並べて見る")
            case .gutSNS: ("集めた菌たちが\nその日の記録をつぶやく", "友だちの腸をフォローして眺める")
            }
        }
    }
#endif
