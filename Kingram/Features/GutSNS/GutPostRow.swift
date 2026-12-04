import SwiftUI

/// 腸内SNS のタイムラインの投稿 1 件。菌のアイコン・投稿者の名前・@ の名前・時刻・本文・いいねの数を出す。
/// 利用者は眺めるだけのため、押せるものを置かない。
struct GutPostRow: View {
    /// 出す投稿
    let post: GutPost
    /// 投稿者の菌。菌ではないアカウントと、同梱のデータに無い菌の時は nil
    let bacterium: Bacterium?
    /// 時刻を「N 分前」にする時の今の時刻
    let now: Date

    /// アイコンの右に、名前の行・本文・いいねの数を縦に並べた行
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            GutPostAvatar(bacterium: bacterium)
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    "\(Text(post.author.name).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Palette.ink)) @\(post.author.handle) · \(relativePostTime(postedDateTime: post.postedDateTime, now: now))"
                )
                .font(.system(size: 10.5))
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
                Text(post.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                    // 4: 見本の本文の行の高さ (12.5px の 1.5 倍) に近づけるため
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                // 見本の「♥」の文字を、iOS の記号 (SF Symbols) の塗ったハートに読み替えた
                Text("\(Image(systemName: "heart.fill")) \(formattedLikes(likes: post.likes))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gut_post")
    }
}

/// 投稿者のアイコン。菌の色を薄く敷いた丸の上に、菌の画面と同じ色と形の菌を 1 匹描く。
struct GutPostAvatar: View {
    /// 描く菌。nil の時は、見本の「腸内ニュース速報」と同じ灰色がかった青の球を描く
    let bacterium: Bacterium?

    /// 見本の `.post svg` (34px の丸に、色を 18% の濃さで敷き、菌を 1.5 倍で描く) に合わせたアイコン
    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.18))
            switch gutPostAvatarShape(bacterium: bacterium) {
            case .coccus:
                Circle().fill(color).frame(width: 12, height: 12)
            case .rod:
                Capsule().fill(color).frame(width: 21, height: 7.8)
            case .branched:
                Path { path in
                    path.move(to: CGPoint(x: 17, y: 26))
                    path.addLine(to: CGPoint(x: 17, y: 17))
                    path.addLine(to: CGPoint(x: 9.5, y: 8))
                    path.move(to: CGPoint(x: 17, y: 17))
                    path.addLine(to: CGPoint(x: 24.5, y: 8))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 5.1, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }

    /// 描く色
    private var color: Color {
        Color(hex: gutPostAvatarColorHex(bacterium: bacterium))
    }
}

/// 投稿者のアイコンに描く菌の形。菌が無い時は、見本の「腸内ニュース速報」と同じ球。
func gutPostAvatarShape(bacterium: Bacterium?) -> BacteriumShape {
    bacterium?.shape ?? .coccus
}

/// 投稿者のアイコンの色 (0xRRGGBB)。菌の色が "#RRGGBB" の形で読める時はその色、菌が無い時と読めない時は、
/// 見本の「腸内ニュース速報」の色 (#5B6B8C。`documents/design/mock-2026-12-04/index.html` の腸内ニュース速報の投稿)。
func gutPostAvatarColorHex(bacterium: Bacterium?) -> UInt32 {
    guard let colorHex = bacterium?.colorHex, colorHex.count == 7, colorHex.first == "#",
        colorHex.dropFirst().allSatisfy(\.isHexDigit), let hex = UInt32(colorHex.dropFirst(), radix: 16)
    else {
        return 0x5B6B8C
    }
    return hex
}

/// 投稿者の菌を同梱のデータから引く。菌ではないアカウント (bacteriumID が nil)・同梱のデータに無い ID・
/// 同梱のデータを渡していない時は nil。
func gutPostAuthorBacterium(author: GutPostAuthor, master: Master?) -> Bacterium? {
    author.bacteriumID.flatMap { bacteriumID in master?.bacteria.first { $0.id == bacteriumID } }
}
