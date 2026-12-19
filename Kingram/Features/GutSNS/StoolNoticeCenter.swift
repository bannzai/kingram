import Foundation
import Observation
import SwiftUI

/// 出したうんちの知らせの ID と出した日時を覚える置き場所 (UserDefaults のキー)。同じ知らせを 2 回出さないため (issue #30 の agent の決定)
private let shownStoolNoticeDateTimesKey = "shownStoolNoticeDateTimes"

/// 出した知らせの ID を覚えておく長さ (秒)。48 時間: 知らせの寿命 (`functions/src/public_gut.ts` の STOOL_NOTICE_LIFETIME_MS の 24 時間) の 2 倍。
/// 寿命の内の知らせはサーバーがまた返すため、その間は ID を捨てない。端末とサーバーの時計がずれても寿命の内に捨てないよう、寿命より長くした
let shownStoolNoticeRetention: TimeInterval = 48 * 60 * 60

/// 出した知らせの ID と出した日時 `shownDateTimes` に `newNoticeID` を `now` に出したとして足し、`now` から `shownStoolNoticeRetention` より前に出したものを捨てて返す。
/// 数で捨てない: 寿命の内に届く知らせの数には上限が無く、数で捨てると寿命の内の知らせをもう一度出すため
func rememberedStoolNoticeShownDateTimes(shownDateTimes: [String: Date], newNoticeID: String, now: Date) -> [String: Date] {
    shownDateTimes.merging([newNoticeID: now]) { _, new in new }.filter { now.timeIntervalSince($0.value) <= shownStoolNoticeRetention }
}

/// フォローしている人の数を書く UserDefaults のキー。まだ確かめていない時はキーが無い
private let followingCountKey = "followingCount"

/// `server` からフォロー中の知らせだけを受け取り (投稿は読まない)、まだ出していないものを `noticeCenter` に出させる。アプリが前に出た時に呼ぶ。
/// フォローしている人が 0 人と確かめてある時は `server` を呼ばない (issue #154 の費用の歯止め)。受け取ったフォローしている人の数は `noticeCenter` に覚えさせる。
/// 受け取りの途中でフォローの状態を変えた時は出させない (受け取りを始める前の番号を渡す。`StoolNoticeCenter.invalidateNoticeFetches()`)。受け取れない時は何もしない
func presentFollowingStoolNotices(server: any KingramServer, noticeCenter: StoolNoticeCenter) async {
    guard noticeCenter.followingCount != 0 else { return }
    let noticeFetchNumber = noticeCenter.noticeFetchNumber
    guard let notices = try? await server.fetchFollowingStoolNotices() else { return }
    noticeCenter.recordFollowingCount(followingCount: notices.followCodes.count, fetchNumber: noticeFetchNumber)
    noticeCenter.present(notices: notices.stoolNotices, fetchNumber: noticeFetchNumber, now: .now)
}

/// フォローしている人のうんちの知らせを、1 つずつ 1 回だけ出すもの。出した知らせの ID と、フォローしている人の数を覚える。
@Observable final class StoolNoticeCenter {
    /// 今出している知らせ。出していない時は nil
    private(set) var presentedNotice: FollowingFeed.StoolNotice?
    /// 知らせの受け取りの番号。フォロー・フォローをやめる・ブロック・データの削除のたびに進める。受け取りを始めた時の番号を
    /// `present(notices:fetchNumber:now:)`・`recordFollowingCount(followingCount:fetchNumber:)` に渡し、違う時は出さず覚えない
    /// (ブロックする前に始めた受け取りが、ブロックした人の知らせを後から出さないため。フォローする前に始めた受け取りの 0 人で、フォローした後の数を上書きしないため)
    @ObservationIgnored private(set) var noticeFetchNumber = 0
    /// フォローしている人の数。この端末でまだ確かめていない時は nil (0 人と決めつけず、サーバーで確かめるため)
    @ObservationIgnored private(set) var followingCount: Int?
    /// 出した知らせの ID と出した日時
    private var shownDateTimes: [String: Date]
    /// 出した知らせの ID を書く UserDefaults。nil の時はメモリにだけ持つ (UI テストで前の起動の記憶を持ち越さないため)
    @ObservationIgnored private let userDefaults: UserDefaults?

    /// `userDefaults` から出した知らせの ID を読んで作る。class には memberwise init が無いため書く
    init(userDefaults: UserDefaults?) {
        self.userDefaults = userDefaults
        shownDateTimes = (userDefaults?.dictionary(forKey: shownStoolNoticeDateTimesKey) as? [String: Date]) ?? [:]
        followingCount = userDefaults?.object(forKey: followingCountKey) as? Int
    }

    /// 知らせの受け取りの番号を進め、フォローしている人の数を確かめていない状態に戻す。フォローの状態を変えた後に呼び、それより前に始めた受け取りの知らせを出さず、
    /// フォローしている人の数を覚えないようにする (変えた後の数を読めなかった時も、0 人のまま知らせの受け取りを止めないため)
    func invalidateNoticeFetches() {
        noticeFetchNumber += 1
        followingCount = nil
        userDefaults?.removeObject(forKey: followingCountKey)
    }

    /// フォローしている人の数 `followingCount` を覚える。`fetchNumber` (受け取りを始めた時の `noticeFetchNumber`) が今の番号と違う時は覚えない
    func recordFollowingCount(followingCount: Int, fetchNumber: Int) {
        guard fetchNumber == noticeFetchNumber else { return }
        self.followingCount = followingCount
        userDefaults?.set(followingCount, forKey: followingCountKey)
    }

    /// `notices` のうち、まだ出していない一番新しい知らせを出し、`now` に出したと覚える。出している途中は何もしない。
    /// 出していない知らせが無い時と、`fetchNumber` (受け取りを始めた時の `noticeFetchNumber`) が今の番号と違う時は何もしない
    func present(notices: [FollowingFeed.StoolNotice], fetchNumber: Int, now: Date) {
        guard fetchNumber == noticeFetchNumber, presentedNotice == nil, let notice = notices.first(where: { shownDateTimes[$0.id] == nil }) else { return }
        shownDateTimes = rememberedStoolNoticeShownDateTimes(shownDateTimes: shownDateTimes, newNoticeID: notice.id, now: now)
        userDefaults?.set(shownDateTimes, forKey: shownStoolNoticeDateTimesKey)
        presentedNotice = notice
    }

    /// `noticeID` の知らせを出していれば閉じる。別の知らせを出している時は何もしない (前に閉じた知らせの時間切れで、次の知らせを閉じないため)
    func dismiss(noticeID: FollowingFeed.StoolNotice.ID) {
        if presentedNotice?.id == noticeID {
            presentedNotice = nil
        }
    }
}

/// 画面の上に重ねる、うんちの知らせ。菌が跳ねる動きで出て、押すか 4 秒たつと消える。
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
            Text(stoolNoticeText(departedCount: notice.departedCount))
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
            guard let autoDismissDelay = Self.autoDismissDelay else { return }
            // 押して消えた (task が取り消された) 時は閉じない
            guard (try? await Task.sleep(for: autoDismissDelay)) != nil else { return }
            onDismiss()
        }
    }

    /// 押さずに消えるまでの長さ。4 秒: 2 行の文を読み終えられる長さ。
    /// UI テストが `-uiTestStoolNoticeStays` で起動した時は nil (押すまで消さない)。知らせが出たことを確かめてから押すまでに、
    /// GitHub Actions の runner では 4 秒を超えることがあり、押す前に消えてテストが落ちたため (run 50484978781)
    private static var autoDismissDelay: Duration? {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uiTestStoolNoticeStays") { return nil }
        #endif
        return .seconds(4)
    }
}

/// フォロー中の腸でうんちがあった知らせの文を返す。旅立った菌の数 (`departedCount`) は数字で出さず、1 匹以上なら旅立ったことだけを足す (issue #121)。
func stoolNoticeText(departedCount: Int) -> String {
    departedCount > 0 ? "フォロー中の腸でうんち\n菌たちが旅立った" : "フォロー中の腸でうんち"
}
