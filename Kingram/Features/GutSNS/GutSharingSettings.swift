import Foundation
import Observation

/// フォローした人にうんちを知らせるかを書く UserDefaults のキー
private let stoolNoticeEnabledKey = "gutSharing.stoolNoticeEnabled"
/// うんちの形も知らせるかを書く UserDefaults のキー
private let stoolFormNoticeEnabledKey = "gutSharing.stoolFormNoticeEnabled"
/// 自分の腸を公開しているかを書く UserDefaults のキー。まだ確かめていない時はキーが無い
private let publishedKey = "gutSharing.published"

/// 腸を公開している人 (知らせを送る側) が決める、フォローした人へのうんちの知らせの設定と、この端末が確かめた自分の腸の公開の状態 (issue #154)。
/// 端末の UserDefaults にだけ持ち、サーバーには置かない。公開していないと確かめた時 (公開をやめた時・自分のデータを全部消した時を含む) は、知らせの設定を既定 (どちらも切) に戻す
@Observable final class GutSharingSettings {
    /// フォローした人にうんちを知らせるか。既定は切 (owner の決定。issue #154)
    private(set) var isStoolNoticeEnabled: Bool
    /// うんちの形も知らせるか。既定は切 (owner の決定。issue #154)。うんちを知らせる時だけ入る
    private(set) var isStoolFormNoticeEnabled: Bool
    /// 自分の腸を公開しているか。この端末でまだ確かめていない時は nil (公開していないと決めつけず、サーバーで確かめるため)
    private(set) var isPublished: Bool?
    /// 設定を書く UserDefaults。nil の時はメモリにだけ持つ (UI テストで前の起動の設定を持ち越さないため)
    @ObservationIgnored private let userDefaults: UserDefaults?

    /// `userDefaults` から前に決めた設定と公開の状態を読んで作る。書いていない設定は既定 (切) にする。class には memberwise init が無いため書く
    init(userDefaults: UserDefaults?) {
        self.userDefaults = userDefaults
        // false: どちらの設定も既定は切 (owner の決定。issue #154)。UserDefaults の bool(forKey:) も書いていないキーを false で返す
        isStoolNoticeEnabled = userDefaults?.bool(forKey: stoolNoticeEnabledKey) ?? false
        // false: 上と同じ owner の決定
        isStoolFormNoticeEnabled = userDefaults?.bool(forKey: stoolFormNoticeEnabledKey) ?? false
        isPublished = userDefaults?.object(forKey: publishedKey) as? Bool
    }

    /// 今のうんちを知らせる時か。うんちを知らせる設定が入っていて、公開していると確かめてある時だけ true
    var isStoolNoticeSent: Bool {
        isStoolNoticeEnabled && isPublished == true
    }

    /// 形 `form` のうんちを知らせる時に送る形を返す。形も知らせる設定が切の時は nil (形を送らない)
    func noticedStoolForm(form: StoolForm) -> StoolForm? {
        isStoolFormNoticeEnabled ? form : nil
    }

    /// フォローした人にうんちを知らせるかを `isEnabled` にする。切にした時は形も知らせない (形の設定はうんちを知らせる時だけ入るため)
    func setStoolNoticeEnabled(isEnabled: Bool) {
        isStoolNoticeEnabled = isEnabled
        isStoolFormNoticeEnabled = isStoolFormNoticeEnabled && isEnabled
        save()
    }

    /// うんちの形も知らせるかを `isEnabled` にする。うんちを知らせる設定が切の時は入らない
    func setStoolFormNoticeEnabled(isEnabled: Bool) {
        isStoolFormNoticeEnabled = isEnabled && isStoolNoticeEnabled
        save()
    }

    /// 自分の腸を公開しているかを確かめた結果 `isPublished` を覚える。公開していない時は知らせの設定を既定 (どちらも切) に戻す
    func recordPublished(isPublished: Bool) {
        self.isPublished = isPublished
        if !isPublished {
            isStoolNoticeEnabled = false
            isStoolFormNoticeEnabled = false
        }
        save()
    }

    /// 今の設定と公開の状態を UserDefaults に書く
    private func save() {
        userDefaults?.set(isStoolNoticeEnabled, forKey: stoolNoticeEnabledKey)
        userDefaults?.set(isStoolFormNoticeEnabled, forKey: stoolFormNoticeEnabledKey)
        userDefaults?.set(isPublished, forKey: publishedKey)
    }
}

/// 今日のうんち (形 `form`、旅立った菌の数 `departedCount`) を、`settings` が知らせる時だけ `server` に知らせる。形は形も知らせる設定の時だけ送る。
/// 知らせない時は `server` を呼ばない (知らせの設定が切の人と、公開していない人の呼び出しを減らすため。issue #154)。失敗しても記録には関わらないため何もしない
func noticeStoolIfAllowed(server: any KingramServer, settings: GutSharingSettings, departedCount: Int, form: StoolForm) async {
    guard settings.isStoolNoticeSent else { return }
    try? await server.noticeStool(departedCount: departedCount, form: settings.noticedStoolForm(form: form))
}
