import Foundation
import Testing

@testable import Kingram

/// 腸を公開している人のうんちの知らせの設定と、費用の歯止め (公開していない人・フォローしていない人はサーバーを呼ばない) のテスト (issue #154)。
@MainActor
struct GutSharingSettingsTests {
    /// テストごとに空の UserDefaults を作る (アプリの端末の設定に触れないため)
    private func makeEmptyDefaults() throws -> UserDefaults {
        let suiteName = "GutSharingSettingsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// 公開していて、`isStoolNoticeEnabled`・`isStoolFormNoticeEnabled` にした設定
    private func publishedSettings(isStoolNoticeEnabled: Bool, isStoolFormNoticeEnabled: Bool) -> GutSharingSettings {
        let settings = GutSharingSettings(userDefaults: nil)
        settings.recordPublished(isPublished: true)
        settings.setStoolNoticeEnabled(isEnabled: isStoolNoticeEnabled)
        settings.setStoolFormNoticeEnabled(isEnabled: isStoolFormNoticeEnabled)
        return settings
    }

    // MARK: - 設定

    /// 何も書いていない端末では、うんちを知らせる設定も形も知らせる設定も切で、公開の状態はまだ確かめていない。
    @Test func bothSettingsDefaultToOff() throws {
        let settings = GutSharingSettings(userDefaults: try makeEmptyDefaults())
        #expect(settings.isStoolNoticeEnabled == false)
        #expect(settings.isStoolFormNoticeEnabled == false)
        #expect(settings.isPublished == nil)
        #expect(settings.isStoolNoticeSent == false)
    }

    /// 形も知らせる設定は、うんちを知らせる設定が入っている時だけ入る。うんちを知らせる設定を切にすると、形も知らせる設定も切になる。
    @Test func formNoticeOnlyWhileStoolNoticeIsOn() {
        let settings = GutSharingSettings(userDefaults: nil)
        settings.setStoolFormNoticeEnabled(isEnabled: true)
        #expect(settings.isStoolFormNoticeEnabled == false)
        settings.setStoolNoticeEnabled(isEnabled: true)
        settings.setStoolFormNoticeEnabled(isEnabled: true)
        #expect(settings.isStoolFormNoticeEnabled)
        settings.setStoolNoticeEnabled(isEnabled: false)
        #expect(settings.isStoolFormNoticeEnabled == false)
    }

    /// 公開していないと確かめた時 (公開をやめた時・データを全部消した時) は、どちらの設定も切に戻す。公開していると確かめた時は戻さない。
    @Test func unpublishingResetsSettings() {
        let settings = publishedSettings(isStoolNoticeEnabled: true, isStoolFormNoticeEnabled: true)
        settings.recordPublished(isPublished: true)
        #expect(settings.isStoolNoticeEnabled && settings.isStoolFormNoticeEnabled)
        settings.recordPublished(isPublished: false)
        #expect(settings.isStoolNoticeEnabled == false)
        #expect(settings.isStoolFormNoticeEnabled == false)
        #expect(settings.isPublished == false)
    }

    /// 設定と公開の状態は UserDefaults に書き、次の起動 (同じ UserDefaults から作り直した時) に読める。
    @Test func settingsPersistAcrossLaunches() throws {
        let defaults = try makeEmptyDefaults()
        let settings = GutSharingSettings(userDefaults: defaults)
        settings.recordPublished(isPublished: true)
        settings.setStoolNoticeEnabled(isEnabled: true)
        settings.setStoolFormNoticeEnabled(isEnabled: true)
        let relaunched = GutSharingSettings(userDefaults: defaults)
        #expect(relaunched.isPublished == true)
        #expect(relaunched.isStoolNoticeEnabled)
        #expect(relaunched.isStoolFormNoticeEnabled)
    }

    // MARK: - うんちの知らせを送るか

    /// うんちを知らせる設定が切の時は、公開していても `noticeStool` を呼ばない。
    @Test func noticeOffDoesNotCallNoticeStool() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        await noticeStoolIfAllowed(
            server: server, settings: publishedSettings(isStoolNoticeEnabled: false, isStoolFormNoticeEnabled: false), departedCount: 3, form: .banana)
        #expect(server.noticedStools.isEmpty)
    }

    /// うんちを知らせる設定でも、公開していない時と公開をまだ確かめていない時は `noticeStool` を呼ばない。
    @Test func notPublishedDoesNotCallNoticeStool() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        let unknown = GutSharingSettings(userDefaults: nil)
        unknown.setStoolNoticeEnabled(isEnabled: true)
        await noticeStoolIfAllowed(server: server, settings: unknown, departedCount: 3, form: .banana)
        let unpublished = publishedSettings(isStoolNoticeEnabled: true, isStoolFormNoticeEnabled: true)
        unpublished.recordPublished(isPublished: false)
        await noticeStoolIfAllowed(server: server, settings: unpublished, departedCount: 3, form: .banana)
        #expect(server.noticedStools.isEmpty)
    }

    /// うんちを知らせる設定で形も知らせる設定が切の時は、旅立った菌の数だけを送り、形を送らない。
    @Test func formOffSendsNoForm() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        await noticeStoolIfAllowed(
            server: server, settings: publishedSettings(isStoolNoticeEnabled: true, isStoolFormNoticeEnabled: false), departedCount: 3, form: .banana)
        let noticed = try #require(server.noticedStools.first)
        #expect(server.noticedStools.count == 1)
        #expect(noticed.departedCount == 3)
        #expect(noticed.form == nil)
    }

    /// 形も知らせる設定の時は、記録した形を送る。
    @Test func formOnSendsForm() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        await noticeStoolIfAllowed(
            server: server, settings: publishedSettings(isStoolNoticeEnabled: true, isStoolFormNoticeEnabled: true), departedCount: 0, form: .watery)
        let noticed = try #require(server.noticedStools.first)
        #expect(noticed.departedCount == 0)
        #expect(noticed.form == .watery)
    }

    // MARK: - アプリが前に出た時の知らせの受け取り

    /// アプリが前に出た時は、知らせだけの受け取りを呼び、投稿を読む受け取り (`fetchFollowingFeed`) を呼ばない。受け取ったフォローしている人の数を覚える。
    @Test func foregroundReadsOnlyNotices() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.followingStoolNotices = FollowingStoolNotices(
            followCodes: ["FRND2345"],
            stoolNotices: [FollowingFeed.StoolNotice(id: "n1", departedCount: 2, noticedDateTime: .now, form: .hard)])
        let center = StoolNoticeCenter(userDefaults: nil)
        await presentFollowingStoolNotices(server: server, noticeCenter: center)
        #expect(server.fetchFollowingStoolNoticesCount == 1)
        #expect(server.fetchFollowingFeedCount == 0)
        #expect(center.presentedNotice?.id == "n1")
        #expect(center.presentedNotice?.form == .hard)
        #expect(center.followingCount == 1)
    }

    /// フォローしている人が 0 人と確かめてある時は、アプリが前に出てもサーバーを呼ばない。まだ確かめていない時は呼び、0 人を覚えた後は呼ばない。
    @Test func foregroundSkipsWhenFollowingNobody() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.followingStoolNotices = FollowingStoolNotices(followCodes: [], stoolNotices: [])
        let center = StoolNoticeCenter(userDefaults: nil)
        await presentFollowingStoolNotices(server: server, noticeCenter: center)
        #expect(server.fetchFollowingStoolNoticesCount == 1)
        #expect(center.followingCount == 0)
        await presentFollowingStoolNotices(server: server, noticeCenter: center)
        #expect(server.fetchFollowingStoolNoticesCount == 1)
        #expect(server.fetchFollowingFeedCount == 0)
    }

    /// フォローの状態を変えた後に、変える前に始めた受け取りの人数を覚えない (フォローした後の 1 人を、フォローする前の 0 人で上書きしないため)。
    @Test func staleFetchDoesNotOverwriteFollowingCount() {
        let center = StoolNoticeCenter(userDefaults: nil)
        let staleFetchNumber = center.noticeFetchNumber
        center.invalidateNoticeFetches()
        center.recordFollowingCount(followingCount: 1, fetchNumber: center.noticeFetchNumber)
        center.recordFollowingCount(followingCount: 0, fetchNumber: staleFetchNumber)
        #expect(center.followingCount == 1)
    }

    /// フォローの状態を変えると、0 人と覚えていた数を確かめていない状態に戻し、次にアプリが前に出た時は知らせを読む (フォローした後の読み直しに失敗しても止めたままにしないため)。
    @Test func changingFollowsForgetsZeroFollowingCount() async {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.followingStoolNotices = FollowingStoolNotices(followCodes: [], stoolNotices: [])
        let center = StoolNoticeCenter(userDefaults: nil)
        await presentFollowingStoolNotices(server: server, noticeCenter: center)
        #expect(center.followingCount == 0)
        center.invalidateNoticeFetches()
        #expect(center.followingCount == nil)
        await presentFollowingStoolNotices(server: server, noticeCenter: center)
        #expect(server.fetchFollowingStoolNoticesCount == 2)
    }

    // MARK: - 公開していない人の投稿の送り

    /// 公開していないと端末で確かめてある時は、投稿を作っても公開の状態をサーバーで確かめず、送らない。
    @Test func notPublishedSkipsFetchMyPublicGut() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "MYGUT234")
        let settings = GutSharingSettings(userDefaults: nil)
        settings.recordPublished(isPublished: false)
        #expect(try await source(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "今日の投稿")]), server: server, settings: settings).posts(request: request, isPulled: false).map(\.text) == ["今日の投稿"])
        #expect(server.fetchMyPublicGutCount == 0)
        #expect(server.submittedPosts.isEmpty)
    }

    /// 公開の状態をまだ確かめていない時は、サーバーで確かめ、公開していれば送り、確かめた結果を覚える。
    @Test func unknownPublicationChecksServerAndRemembers() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: "MYGUT234")
        let settings = GutSharingSettings(userDefaults: nil)
        _ = try await source(writer: FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "今日の投稿")]), server: server, settings: settings).posts(request: request, isPulled: false)
        #expect(server.fetchMyPublicGutCount == 1)
        #expect(server.submittedPosts == [[bifidobacteriumGutPostDraft(text: "今日の投稿")]])
        #expect(settings.isPublished == true)
    }

    /// 公開していないと確かめた結果を覚え、次の投稿からはサーバーで確かめない。
    @Test func rememberedUnpublishedStopsLaterChecks() async throws {
        let server = CountingKingramServer(gutPostAnswer: nil)
        server.myPublicGut = MyPublicGut(followCode: nil)
        let settings = GutSharingSettings(userDefaults: nil)
        let writer = FakeGutPostWriter(answer: [bifidobacteriumGutPostDraft(text: "1 回目")])
        let gutPostSource = source(writer: writer, server: server, settings: settings)
        _ = try await gutPostSource.posts(request: request, isPulled: false)
        #expect(settings.isPublished == false)
        writer.answer = [bifidobacteriumGutPostDraft(text: "2 回目")]
        #expect(try await gutPostSource.posts(request: request, isPulled: true).map(\.text) == ["2 回目", "1 回目"])
        #expect(writer.receivedArguments.count == 2)
        #expect(server.fetchMyPublicGutCount == 1)
        #expect(server.submittedPosts.isEmpty)
    }

    /// 2026-12-05 12:00 (UTC)。端末の時間帯が UTC から 12 時間以内なら、どれも同じ日の中ほどになる
    private let now = Date(timeIntervalSince1970: 1_796_428_800 + 12 * 60 * 60)
    /// 記録を変えずに開き直す・引っ張る時の依頼
    private let request = GutPostRequest(meals: [], walkMinutes: 10, stool: nil)

    /// `writer` に Private Cloud Compute の道で書かせ、`settings` の公開の状態で送るかを決める `DailyGutPostSource`
    private func source(writer: FakeGutPostWriter, server: CountingKingramServer, settings: GutSharingSettings) -> DailyGutPostSource {
        let master = try! loadBundledJSON(type: Master.self, resource: "Master")
        let samplePosts = try! loadBundledJSON(type: [GutPost].self, resource: "SampleGutPosts")
        return DailyGutPostSource(
            generator: PrivateCloudComputeGutPostGenerator(
                writer: writer, bacteria: master.bacteria, foods: master.foods, samplePosts: samplePosts, now: { [now] in now }),
            server: server, sampleSource: SampleGutPostSource(samplePosts: samplePosts, postsPerOpen: 3),
            cache: GutPostCache(fileURL: URL.temporaryDirectory.appending(path: "GutSharingSettingsTests-\(UUID().uuidString).json")),
            isSendingAllowed: { _ in true }, sharingSettings: settings, now: { [now] in now })
    }
}
