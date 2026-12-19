import { assertNotInMaintenance } from "./maintenance/firebase-functions-maintenance-guard";
import type { MaintenanceState } from "./maintenance/maintenance-state";

// 腸内SNS の callable のうち、メンテナンス中に断るもの (owner の答え「サーバーの歯止めを足す」。issue #154)。
// メンテナンスは費用が増えた時に owner か利用料の見張りが入れるため、SNS の読み書き (Firestore の費用) も止める。

/**
 * メンテナンス中に断る SNS の callable の名前 (src/index.ts の export の名前)。
 * データの全削除 (`deleteMyData`)・公開の停止 (`unpublishGut`)・フォローの解除 (`unfollowGut`)・ブロック (`blockGut`) は入れない:
 * 利用者が自分のデータと、見えるものを減らす操作で、メンテナンス中にも行えるようにするため。
 * 自分の公開の状態 (`fetchMyPublicGut`) も入れない: 公開の停止の画面が、今の状態を読んでから出すため。
 * フォロー中の知らせ (`fetchFollowingStoolNotices`) も入れない: 腸の公開とフォローの画面が、フォローの解除に使うフォローの ID の一覧をここから読むため。
 * メンテナンス中は知らせを読まずにフォローの ID だけを返す (`public_gut.ts` の `fetchFollowingStoolNotices`)
 */
export const SNS_CALLABLES_REFUSED_IN_MAINTENANCE: ReadonlySet<string> = new Set([
  "submitGutPosts",
  "publishGut",
  "changeFollowCode",
  "noticeStool",
  "followGut",
  "reportGut",
  "fetchFollowingFeed",
]);

/**
 * SNS の callable `name` を実行する前に呼ぶ。`name` が `SNS_CALLABLES_REFUSED_IN_MAINTENANCE` にあり、メンテナンス中なら HttpsError("unavailable") を投げる
 * (`assertNotInMaintenance`)。ほかの名前は何もしない
 */
export async function refuseSNSCallableInMaintenance({
  name,
  readMaintenanceState,
}: {
  name: string;
  readMaintenanceState: () => Promise<MaintenanceState>;
}): Promise<void> {
  if (SNS_CALLABLES_REFUSED_IN_MAINTENANCE.has(name)) {
    await assertNotInMaintenance(readMaintenanceState);
  }
}
