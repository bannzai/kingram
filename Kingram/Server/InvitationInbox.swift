import Observation

/// 開かれた招待のリンク (`kingram://follow?code=...`) のフォローの ID を、腸内SNS の画面へ渡す受け口。
/// 腸内SNS の画面がフォローを済ませたら nil に戻す。
@Observable final class InvitationInbox {
    /// まだフォローしていない、開かれたリンクのフォローの ID
    var followCode: String?
}
