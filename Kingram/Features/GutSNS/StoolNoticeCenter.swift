import Foundation
import Observation
import SwiftUI

/// 出したお通じの知らせの ID を覚える置き場所 (UserDefaults のキー)。同じ知らせを 2 回出さないため (issue #30 の agent の決定)
private let shownStoolNoticeIDsKey = "shownStoolNoticeIDs"

/// 覚えておく出した知らせの ID の数の上限。200: 知らせの寿命 (24 時間) の間にフォロー先から届く数より十分多く、UserDefaults に置いても小さい数
let shownStoolNoticeIDsLimit = 200

/// 出した知らせの ID の並び (古い順) に `newNoticeID` を足し、新しい方から `shownStoolNoticeIDsLimit` 件だけを残して返す
func rememberedStoolNoticeIDs(shownNoticeIDs: [String], newNoticeID: String) -> [String] {
    Array((shownNoticeIDs + [newNoticeID]).suffix(shownStoolNoticeIDsLimit))
}

/// フォローしている人のお通じの知らせを、1 つずつ 1 回だけ出すもの。出した知らせの ID を覚える。
@Observable final class StoolNoticeCenter {
    /// 今出している知らせ。出していない時は nil
    private(set) var presentedNotice: FollowingFeed.StoolNotice?
    /// 出した知らせの ID (古い順)
    private var shownNoticeIDs: [String]
    /// 出した知らせの ID を書く UserDefaults。nil の時はメモリにだけ持つ (UI テストで前の起動の記憶を持ち越さないため)
    @ObservationIgnored private let userDefaults: UserDefaults?

    /// `userDefaults` から出した知らせの ID を読んで作る。class には memberwise init が無いため書く
    init(userDefaults: UserDefaults?) {
        self.userDefaults = userDefaults
        shownNoticeIDs = userDefaults?.stringArray(forKey: shownStoolNoticeIDsKey) ?? []
    }

    /// `notices` のうち、まだ出していない一番新しい知らせを出し、出したと覚える。出している途中は何もしない。
    /// 出していない知らせが無ければ何もしない
    func present(notices: [FollowingFeed.StoolNotice]) {
        guard presentedNotice == nil, let notice = notices.first(where: { !shownNoticeIDs.contains($0.id) }) else { return }
        shownNoticeIDs = rememberedStoolNoticeIDs(shownNoticeIDs: shownNoticeIDs, newNoticeID: notice.id)
        userDefaults?.set(shownNoticeIDs, forKey: shownStoolNoticeIDsKey)
        presentedNotice = notice
    }

    /// `noticeID` の知らせを出していれば閉じる。別の知らせを出している時は何もしない (前に閉じた知らせの時間切れで、次の知らせを閉じないため)
    func dismiss(noticeID: FollowingFeed.StoolNotice.ID) {
        if presentedNotice?.id == noticeID {
            presentedNotice = nil
        }
    }
}

/// 画面の上に重ねる、お通じの知らせ。菌が跳ねる動きで出て、押すか 4 秒たつと消える。
struct StoolNoticeOverlay: View {
    /// 出す知らせ
    let notice: FollowingFeed.StoolNotice
    /// 閉じる時に呼ぶ
    let onDismiss: () -> Void

    /// 跳ねる動きの段階
    @State private var isBouncing = false

    /// 下から出る札
    var body: some View {
        // 8pt: 菌の印どうしと、印と文の間を、同じまとまりに見せる最小の間隔
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Palette.stool)
                        // 14pt: 札の文字に並べて菌に見える大きさ
                        .frame(width: 14, height: 14)
                        // 10pt 跳ねる・0.35 秒のばね・3 回・0.08 秒ずつずらす: 菌が順に弾んで見え、4 秒の表示の間に動きが終わる値
                        .offset(y: isBouncing ? -10 : 0)
                        .animation(.spring(response: 0.35, dampingFraction: 0.4).repeatCount(3).delay(Double(index) * 0.08), value: isBouncing)
                }
            }
            Text("フォロー中の腸でお通じ\n菌が \(notice.departedCount) 匹 旅立った")
                .font(.system(size: 14, weight: .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.primary)
        }
        // 16・24pt: 腸内SNS の画面の外側の余白 (16pt) と、メンテナンス中の画面の余白 (24pt) にそろえた
        .padding(.vertical, 16)
        .padding(.horizontal, 24)
        // 背景の上に重ねて出すため、ほかの画面の枠と同じ面の色と細い線で区切る (半透明のガラス風にしない)
        // 角丸 14pt と 1pt の線: 腸内SNS のタイムラインの枠 (GutSNSScreen の postList の角丸 14pt と区切り線 1pt) とそろえる
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator), lineWidth: 1))
        // 96pt: 画面の下のタブバー (約 50pt) と、その上の一覧の最後の行に重ならない高さ
        .padding(.bottom, 96)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("stool_notice")
        .task {
            isBouncing = true
            // 4 秒: 2 行の文を読み終えられる長さ。押して消えた (task が取り消された) 時は閉じない
            guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            onDismiss()
        }
    }
}
