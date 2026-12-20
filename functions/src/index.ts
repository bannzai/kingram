import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { setGlobalOptions } from "firebase-functions/v2";
import { type CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";

import { ENFORCE_APP_CHECK } from "./app_check";
import { MAX_DEPARTED_COUNT } from "./gut_posts";
import { readMaintenanceState } from "./maintenance/reader";
import { loadMaster } from "./master";
import {
  blockGut as blockGutWith,
  changeFollowCode as changeFollowCodeWith,
  deleteMyData as deleteMyDataWith,
  fetchFollowingFeed as fetchFollowingFeedWith,
  fetchFollowingStoolNotices as fetchFollowingStoolNoticesWith,
  fetchMyPublicGut as fetchMyPublicGutWith,
  followGut as followGutWith,
  noticeStool as noticeStoolWith,
  publishGut as publishGutWith,
  reportGut as reportGutWith,
  submitGutPosts as submitGutPostsWith,
  unfollowGut as unfollowGutWith,
  unpublishGut as unpublishGutWith,
} from "./public_gut";
import { FUNCTIONS_SERVICE_ACCOUNT } from "./service_account";
import { refuseSNSCallableInMaintenance } from "./sns_maintenance";

initializeApp();

setGlobalOptions({
  // asia-northeast1 (東京): 利用者が日本にいるため。Firestore の場所と同じにする (documents/adr/0003)
  region: "asia-northeast1",
  // Emulator では実行のサービスアカウントを使わない (本番のプロジェクトのサービスアカウントのため)
  ...(process.env.FUNCTIONS_EMULATOR === "true" ? {} : { serviceAccount: FUNCTIONS_SERVICE_ACCOUNT }),
  // 10: 費用の上限は 1 人 1 日の回数の上限 (public_gut.ts) が決め、インスタンスの数は急な呼び出しの増え方を抑えるだけでよいため
  maxInstances: 10,
});

const firestore = getFirestore();

const master = loadMaster();

/** 匿名ログインした利用者の uid を返す。ログインしていなければ HttpsError("unauthenticated") を投げる */
function requireUID(request: CallableRequest): string {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in before calling this function");
  }
  return request.auth.uid;
}

/** onCall の共通の設定。App Check を通った呼び出しだけを受ける (app_check.ts) */
const callableOptions = { enforceAppCheck: ENFORCE_APP_CHECK };

/**
 * 腸内SNS の callable を作る。`name` は export の名前で、メンテナンス中に断るものか (`SNS_CALLABLES_REFUSED_IN_MAINTENANCE`) を名前で決める (issue #154)
 */
function snsCallable<Result>(name: string, run: (request: CallableRequest) => Promise<Result>) {
  return onCall(callableOptions, async (request) => {
    await refuseSNSCallableInMaintenance({ name, readMaintenanceState });
    return run(request);
  });
}

/**
 * 腸を公開している人の端末が Private Cloud Compute で作った投稿を受け取り、公開の投稿に保存する (issue #147)
 */
export const submitGutPosts = snsCallable("submitGutPosts", (request) =>
  submitGutPostsWith({ firestore, uid: requireUID(request), data: request.data, master, now: new Date() }),
);

/** 自分の腸の公開の状態を返す (issue #30) */
export const fetchMyPublicGut = snsCallable("fetchMyPublicGut", (request) => fetchMyPublicGutWith({ firestore, uid: requireUID(request) }));

/** 自分の腸を公開し、フォローの ID を返す (issue #30) */
export const publishGut = snsCallable("publishGut", (request) => publishGutWith({ firestore, uid: requireUID(request), now: new Date() }));

/** 公開中の自分の腸のフォローの ID を、利用者が選んだ ID に変える (issue #90) */
export const changeFollowCode = snsCallable("changeFollowCode", (request) => changeFollowCodeWith({ firestore, uid: requireUID(request), data: request.data }));

/** 自分の腸の公開をやめ、公開の投稿と知らせを消す (issue #30) */
export const unpublishGut = snsCallable("unpublishGut", async (request) => {
  await unpublishGutWith({ firestore, uid: requireUID(request) });
  return {};
});

/** 公開中なら、うんちの知らせを 1 件足す (issue #30) */
export const noticeStool = snsCallable("noticeStool", async (request) => {
  await noticeStoolWith({
    firestore,
    uid: requireUID(request),
    data: request.data,
    now: new Date(),
    maxDepartedCount: MAX_DEPARTED_COUNT,
  });
  return {};
});

/** フォローの ID の人をフォローする (issue #30) */
export const followGut = snsCallable("followGut", async (request) => {
  await followGutWith({ firestore, uid: requireUID(request), data: request.data, now: new Date() });
  return {};
});

/** フォローの ID の人のフォローをやめる (issue #30) */
export const unfollowGut = snsCallable("unfollowGut", async (request) => {
  await unfollowGutWith({ firestore, uid: requireUID(request), data: request.data });
  return {};
});

/** フォローの ID の人をブロックする (issue #30) */
export const blockGut = snsCallable("blockGut", async (request) => {
  await blockGutWith({ firestore, uid: requireUID(request), data: request.data, now: new Date() });
  return {};
});

/** フォローの ID の人か、その人の投稿を通報する (issue #30) */
export const reportGut = snsCallable("reportGut", async (request) => {
  await reportGutWith({ firestore, uid: requireUID(request), data: request.data, now: new Date() });
  return {};
});

/** フォロー中の投稿と、期限の内側のうんちの知らせを返す (issue #30) */
export const fetchFollowingFeed = snsCallable("fetchFollowingFeed", (request) =>
  fetchFollowingFeedWith({ firestore, uid: requireUID(request), foods: master.foods, now: new Date() }),
);

/** フォローしている人のフォローの ID と、期限の内側のうんちの知らせだけを返す。アプリが前に出た時に読む。メンテナンス中は知らせを読まずフォローの ID だけを返す (issue #154) */
export const fetchFollowingStoolNotices = snsCallable("fetchFollowingStoolNotices", async (request) =>
  fetchFollowingStoolNoticesWith({ firestore, uid: requireUID(request), now: new Date(), isInMaintenance: (await readMaintenanceState()).maintenance }),
);

/** 自分のデータを全部消す (issue #30) */
export const deleteMyData = snsCallable("deleteMyData", async (request) => {
  await deleteMyDataWith({ firestore, uid: requireUID(request), now: new Date() });
  return {};
});
