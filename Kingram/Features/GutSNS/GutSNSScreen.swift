import SwiftUI

/// 腸内SNSの画面。腸内細菌たちの投稿をタイムラインに並べ、引っ張って更新すると投稿を受け取り直す。
/// 投稿はアプリの入口が environment で渡す `GutPostSource` からだけ受け取る。
struct GutSNSScreen: View {
    /// 投稿を受け取るもの
    @Environment(\.gutPostSource) private var gutPostSource
    /// 投稿者の菌の色と形を引く、同梱のデータ
    @Environment(\.master) private var master
    /// タイムラインの読み込みの状態。タブを切り替えても残り、タブを開くたびと引っ張るたびに受け取り直す
    @State private var timeline = GutSNSTimeline()

    /// 見出しと、読み込みの段階に応じた中身。どの段階でも引っ張って更新できるよう、全体を 1 つのスクロールに置く
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("腸内タイムライン")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityIdentifier("screen_title_\(AppTab.gutSNS.id)")
                    .padding(.top, 16)
                content
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Palette.background)
        .refreshable {
            await timeline.load(source: gutPostSource)
        }
        .task {
            await timeline.load(source: gutPostSource)
        }
    }

    /// 段階ごとの中身。投稿は受け取った順のまま、並べ替えも間引きもせずに並べる
    @ViewBuilder private var content: some View {
        switch timeline.phase {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .accessibilityIdentifier("gut_sns_loading")
        case .failed:
            message(title: "投稿を読み込めませんでした", detail: "下に引っ張ると読み込み直します")
                .accessibilityIdentifier("gut_sns_failed")
        case .loaded(let posts) where posts.isEmpty:
            message(title: "まだ投稿がありません", detail: "下に引っ張ると読み込み直します")
                .accessibilityIdentifier("gut_sns_empty")
        case .loaded(let posts):
            let now = Date()
            VStack(spacing: 0) {
                ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                    if index > 0 {
                        Rectangle().fill(Palette.line).frame(height: 1)
                    }
                    GutPostRow(
                        post: post,
                        bacterium: post.author.bacteriumID.flatMap { bacteriumID in
                            master?.bacteria.first { $0.id == bacteriumID }
                        },
                        now: now
                    )
                }
            }
            .padding(.horizontal, 12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line, lineWidth: 1))
        }
    }

    /// 投稿が無い時の、真ん中に置く 2 行の案内
    private func message(title: String, detail: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Palette.ink)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    GutSNSScreen()
}
