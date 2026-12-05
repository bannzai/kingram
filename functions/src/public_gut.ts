import { randomInt } from "node:crypto";

import { type DocumentSnapshot, type Firestore, type QueryDocumentSnapshot, Timestamp } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

import type { GeneratedGutPost } from "./gut_posts";

// 腸の公開・フォロー・お通じの知らせ・通報・ブロック・データの削除 (issue #30)。保存する形は owner が承認した型 (issue #30 の本文) のとおり。
// アプリは Firestore を直接読み書きせず、ここの関数を callable で呼ぶ (index.ts)。アプリにはフォローの ID (followCode) だけを見せ、uid は見せない。

/** お通じの知らせの寿命 (ミリ秒)。24 時間: 「寿命を短くする」(owner の決定) の長さとして agent が決めた (issue #30)。期限を過ぎた知らせは Firestore の TTL が消す */
export const STOOL_NOTICE_LIFETIME_MS = 24 * 60 * 60 * 1000;

/** フォローの ID に使う文字。紛らわしい文字 (0・O・1・I・L) を除いた英大文字と数字。手で入れる時に打ち間違えにくくするため */
const FOLLOW_CODE_CHARACTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

/** フォローの ID の長さ。8 文字: 31 種類の文字で約 8.5 × 10^11 通りあり、公開する人の数に対して重なりにくく、手で入れられる長さ */
export const FOLLOW_CODE_LENGTH = 8;

/** フォロー中のタイムラインに、フォローした人 1 人あたり読む投稿の数の上限。30: 1 日に作る投稿 (多くて 8 件) の数日分 */
const FOLLOWING_POSTS_PER_GUT = 30;

/** フォロー中のタイムラインに返す投稿の数の上限。100: 1 回の画面に並べて読み切れる量 */
const FOLLOWING_FEED_LIMIT = 100;

/** フォロー中のタイムラインの投稿 1 件 (callable `fetchFollowingFeed` の答えの 1 件)。誰の腸かの名前は持たない (owner の決定)。 */
export interface FollowingGutPost {
  /** 投稿の ID */
  id: string;
  /** 投稿した人のフォローの ID。通報・ブロックに使い、画面には出さない */
  followCode: string;
  /** 投稿した菌の名前 */
  authorName: string;
  /** 同梱の菌の ID */
  authorBacteriumID: string;
  /** 本文 */
  text: string;
  /** 投稿した日時 (ISO 8601) */
  postedDateTime: string;
}

/** フォローした人のお通じの知らせ 1 件 (callable `fetchFollowingFeed` の答えの 1 件)。 */
export interface FollowingStoolNotice {
  /** 知らせの ID。アプリは出した知らせの ID を覚えて 2 回出さない */
  id: string;
  /** 旅立った菌の数 */
  departedCount: number;
  /** 知らせた日時 (ISO 8601) */
  noticedDateTime: string;
}

/** フォロー中の画面に出すもの (callable `fetchFollowingFeed` の答え)。 */
export interface FollowingFeed {
  /** フォローしている人のフォローの ID (フォローをやめる操作に使う) */
  followCodes: string[];
  /** フォローしている人の投稿を新しい順に並べたもの。ブロックした人の投稿は入れない */
  posts: FollowingGutPost[];
  /** 期限の内側のお通じの知らせ。ブロックした人の知らせは入れない */
  stoolNotices: FollowingStoolNotice[];
}

/** 自分の腸の公開の状態 (callable `fetchMyPublicGut`・`publishGut` の答え)。 */
export interface MyPublicGut {
  /** 公開していればフォローの ID、していなければ null */
  followCode: string | null;
}

/** フォローの ID を 1 つ作る (乱数)。 */
export function createFollowCode(): string {
  return Array.from({ length: FOLLOW_CODE_LENGTH }, () => FOLLOW_CODE_CHARACTERS[randomInt(FOLLOW_CODE_CHARACTERS.length)]).join("");
}

/** 入れられたフォローの ID を、空白を除いて大文字にそろえる。ID の形でなければ HttpsError("invalid-argument") を投げる */
export function normalizeFollowCode(value: unknown): string {
  const followCode = typeof value === "string" ? value.replace(/\s/g, "").toUpperCase() : "";
  if (followCode.length !== FOLLOW_CODE_LENGTH || [...followCode].some((character) => !FOLLOW_CODE_CHARACTERS.includes(character))) {
    throw new HttpsError("invalid-argument", "followCode is not a valid follow code");
  }
  return followCode;
}

/** フォローの ID から、公開中の人の uid を返す。見つからなければ HttpsError("not-found") を投げる */
async function findPublicGutUID({ firestore, followCode }: { firestore: Firestore; followCode: string }): Promise<string> {
  const snapshot = await firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1).get();
  if (snapshot.empty) {
    throw new HttpsError("not-found", "No public gut has this follow code");
  }
  return snapshot.docs[0].id;
}

/** 自分の腸の公開の状態を返す。 */
export async function fetchMyPublicGut({ firestore, uid }: { firestore: Firestore; uid: string }): Promise<MyPublicGut> {
  return { followCode: ((await firestore.collection("publicGuts").doc(uid).get()).get("followCode") as string | undefined) ?? null };
}

/**
 * 自分の腸を公開する。公開済みなら何も変えずに今のフォローの ID を返す (冪等)。
 * フォローの ID がほかの人と重なった時は作り直す (3 回まで。重なる確率は FOLLOW_CODE_LENGTH のコメントのとおり小さい)
 */
export async function publishGut({ firestore, uid, now }: { firestore: Firestore; uid: string; now: Date }): Promise<MyPublicGut> {
  const reference = firestore.collection("publicGuts").doc(uid);
  for (let attempt = 0; attempt < 3; attempt++) {
    const followCode = createFollowCode();
    const published = await firestore.runTransaction(async (transaction) => {
      const [current, sameCode] = await Promise.all([
        transaction.get(reference),
        transaction.get(firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1)),
      ]);
      if (current.exists) {
        return current.get("followCode") as string;
      }
      if (!sameCode.empty) {
        return null;
      }
      transaction.set(reference, { id: uid, followCode, publishedDateTime: Timestamp.fromDate(now) });
      return followCode;
    });
    if (published !== null) {
      return { followCode: published };
    }
  }
  throw new HttpsError("aborted", "Could not create a unique follow code");
}

/**
 * 自分の腸の公開をやめる。`PublicGut` と、その下の `PublicGutPost`・`StoolNotice` を消す。公開していなくても成功する (冪等)。
 * 先に親の `PublicGut` を消し、その後に下の文書を消す: 投稿と知らせの保存 (`savePublishedGutPosts`・`noticeStool`) は親があることを
 * transaction で確かめてから書くため、親を消した後に書かれることはなく、親を消す前に書かれた分は後の削除で消える
 */
export async function unpublishGut({ firestore, uid }: { firestore: Firestore; uid: string }): Promise<void> {
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  await publicGutReference.delete();
  await firestore.recursiveDelete(publicGutReference);
}

/** 公開中の人なら、AI が作った投稿を `PublicGutPost` に保存する。公開していなければ何もしない。公開しているかの確かめと保存を 1 つの transaction で行う (`unpublishGut` の説明) */
export async function savePublishedGutPosts({
  firestore,
  uid,
  posts,
}: {
  firestore: Firestore;
  uid: string;
  posts: GeneratedGutPost[];
}): Promise<void> {
  if (posts.length === 0) {
    return;
  }
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  await firestore.runTransaction(async (transaction) => {
    if (!(await transaction.get(publicGutReference)).exists) {
      return;
    }
    for (const post of posts) {
      transaction.set(publicGutReference.collection("posts").doc(post.id), {
        id: post.id,
        authorName: post.authorName,
        authorBacteriumID: post.authorBacteriumID,
        text: post.text,
        postedDateTime: Timestamp.fromDate(new Date(post.postedDateTime)),
      });
    }
  });
}

/**
 * 公開中の人のお通じを知らせる (`StoolNotice` を 1 件足す)。保存するのは旅立った菌の数と日時だけで、お通じの形は受け取らない。
 * 公開していなければ何もしない。公開しているかの確かめと保存を 1 つの transaction で行う (`unpublishGut` の説明)。
 * 旅立った菌の数が範囲の外なら HttpsError("invalid-argument") を投げる
 */
export async function noticeStool({
  firestore,
  uid,
  data,
  now,
  maxDepartedCount,
}: {
  firestore: Firestore;
  uid: string;
  data: unknown;
  now: Date;
  maxDepartedCount: number;
}): Promise<void> {
  const departedCount = (data as { departedCount?: unknown } | null)?.departedCount;
  if (typeof departedCount !== "number" || !Number.isInteger(departedCount) || departedCount < 0 || departedCount > maxDepartedCount) {
    throw new HttpsError("invalid-argument", "departedCount must be an integer within the limit");
  }
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  const noticeReference = publicGutReference.collection("stoolNotices").doc();
  await firestore.runTransaction(async (transaction) => {
    if (!(await transaction.get(publicGutReference)).exists) {
      return;
    }
    transaction.set(noticeReference, {
      id: noticeReference.id,
      departedCount,
      noticedDateTime: Timestamp.fromDate(now),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + STOOL_NOTICE_LIFETIME_MS)),
    });
  });
}

/**
 * フォローの ID の人をフォローする。自分の腸はフォローできない (HttpsError("invalid-argument"))。フォロー済みなら日時を変えない (冪等)。
 * `Following` にフォローした時のフォローの ID も置く: 相手が公開をやめて `PublicGut` が消えた後でも、その ID でフォローをやめられるようにするため
 */
export async function followGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const followCode = normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode);
  const followedUID = await findPublicGutUID({ firestore, followCode });
  if (followedUID === uid) {
    throw new HttpsError("invalid-argument", "You cannot follow your own gut");
  }
  const reference = firestore.collection("users").doc(uid).collection("following").doc(followedUID);
  await firestore.runTransaction(async (transaction) => {
    if (!(await transaction.get(reference)).exists) {
      transaction.set(reference, { id: followedUID, followCode, followedDateTime: Timestamp.fromDate(now) });
    }
  });
}

/**
 * フォローの ID の人のフォローをやめる。今その ID で公開している人へのフォローと、その ID でフォローした `Following` (相手が公開をやめた後も残る) の両方を消す。
 * フォローしていなくても成功する (冪等)
 */
export async function unfollowGut({ firestore, uid, data }: { firestore: Firestore; uid: string; data: unknown }): Promise<void> {
  const followCode = normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode);
  const followingCollection = firestore.collection("users").doc(uid).collection("following");
  const [publicGutSnapshot, followingSnapshot] = await Promise.all([
    firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1).get(),
    followingCollection.where("followCode", "==", followCode).get(),
  ]);
  const batch = firestore.batch();
  for (const document of [...publicGutSnapshot.docs, ...followingSnapshot.docs]) {
    batch.delete(followingCollection.doc(document.id));
  }
  await batch.commit();
}

/** フォローの ID の人をブロックする (`Block`)。フォローしていればフォローもやめる。ブロック済みなら日時を変えない (冪等) */
export async function blockGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const blockedUID = await findPublicGutUID({ firestore, followCode: normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode) });
  if (blockedUID === uid) {
    throw new HttpsError("invalid-argument", "You cannot block your own gut");
  }
  const userReference = firestore.collection("users").doc(uid);
  const blockReference = userReference.collection("blocks").doc(blockedUID);
  await firestore.runTransaction(async (transaction) => {
    if (!(await transaction.get(blockReference)).exists) {
      transaction.set(blockReference, { id: blockedUID, blockedDateTime: Timestamp.fromDate(now) });
    }
    transaction.delete(userReference.collection("following").doc(blockedUID));
  });
}

/** フォローの ID の人か、その人の投稿を通報する (`Report` を 1 件足す)。投稿の ID は、その人の公開の投稿にある時だけ受け付ける */
export async function reportGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const request = (data ?? {}) as { followCode?: unknown; postID?: unknown };
  const reportedUID = await findPublicGutUID({ firestore, followCode: normalizeFollowCode(request.followCode) });
  const postID = request.postID ?? null;
  if (postID !== null) {
    if (typeof postID !== "string" || postID.length === 0 || postID.includes("/")) {
      throw new HttpsError("invalid-argument", "postID must be null or a post ID");
    }
    if (!(await firestore.collection("publicGuts").doc(reportedUID).collection("posts").doc(postID).get()).exists) {
      throw new HttpsError("not-found", "No post has this ID");
    }
  }
  const reference = firestore.collection("reports").doc();
  await reference.set({
    id: reference.id,
    reporterUID: uid,
    reportedUID,
    reportedPostID: postID,
    reportedDateTime: Timestamp.fromDate(now),
  });
}

/**
 * 公開し直した相手の新しいフォローの ID を、こちらの `Following` に写す。フォロー中の画面に出す ID (今の `PublicGut` の ID) と、
 * `unfollowGut` が相手が公開をやめた後に探す ID (`Following` の ID) をそろえるため。変わっていない文書は書かない (冪等)
 */
async function syncFollowingFollowCodes({
  firestore,
  uid,
  followingDocuments,
  publishedGuts,
}: {
  firestore: Firestore;
  uid: string;
  followingDocuments: QueryDocumentSnapshot[];
  publishedGuts: DocumentSnapshot[];
}): Promise<void> {
  const currentFollowCodes = new Map(publishedGuts.map((publicGut) => [publicGut.id, publicGut.get("followCode") as string]));
  const staleDocuments = followingDocuments.filter(
    (document) => currentFollowCodes.has(document.id) && document.get("followCode") !== currentFollowCodes.get(document.id),
  );
  if (staleDocuments.length === 0) {
    return;
  }
  const batch = firestore.batch();
  for (const document of staleDocuments) {
    batch.update(firestore.collection("users").doc(uid).collection("following").doc(document.id), {
      followCode: currentFollowCodes.get(document.id),
    });
  }
  await batch.commit();
}

/** フォロー中の画面に出すものを返す。ブロックした人と、公開をやめた人の投稿と知らせは入れない。公開し直した相手の新しいフォローの ID を `Following` に写す (`syncFollowingFollowCodes`) */
export async function fetchFollowingFeed({ firestore, uid, now }: { firestore: Firestore; uid: string; now: Date }): Promise<FollowingFeed> {
  const userReference = firestore.collection("users").doc(uid);
  const [followingSnapshot, blocksSnapshot] = await Promise.all([
    userReference.collection("following").get(),
    userReference.collection("blocks").get(),
  ]);
  const blockedUIDs = new Set(blocksSnapshot.docs.map((document) => document.id));
  const followedUIDs = followingSnapshot.docs.map((document) => document.id).filter((followedUID) => !blockedUIDs.has(followedUID));
  const published = (
    await Promise.all(
    followedUIDs.map(async (followedUID) => {
      const publicGutReference = firestore.collection("publicGuts").doc(followedUID);
      const [publicGutSnapshot, postsSnapshot, noticesSnapshot] = await Promise.all([
        publicGutReference.get(),
        publicGutReference.collection("posts").orderBy("postedDateTime", "desc").limit(FOLLOWING_POSTS_PER_GUT).get(),
        publicGutReference.collection("stoolNotices").where("expireDateTime", ">", Timestamp.fromDate(now)).get(),
      ]);
      return { publicGutSnapshot, postsSnapshot, noticesSnapshot };
    }),
    )
  ).filter(({ publicGutSnapshot }) => publicGutSnapshot.exists);
  await syncFollowingFollowCodes({
    firestore,
    uid,
    followingDocuments: followingSnapshot.docs,
    publishedGuts: published.map(({ publicGutSnapshot }) => publicGutSnapshot),
  });
  return {
    followCodes: published.map(({ publicGutSnapshot }) => publicGutSnapshot.get("followCode") as string),
    posts: published
      .flatMap(({ publicGutSnapshot, postsSnapshot }) =>
        postsSnapshot.docs.map((document) => ({
          id: document.id,
          followCode: publicGutSnapshot.get("followCode") as string,
          authorName: document.get("authorName") as string,
          authorBacteriumID: document.get("authorBacteriumID") as string,
          text: document.get("text") as string,
          postedDateTime: (document.get("postedDateTime") as Timestamp).toDate().toISOString(),
        })),
      )
      .sort((left, right) => right.postedDateTime.localeCompare(left.postedDateTime))
      .slice(0, FOLLOWING_FEED_LIMIT),
    stoolNotices: published
      .flatMap(({ noticesSnapshot }) =>
        noticesSnapshot.docs.map((document) => ({
          id: document.id,
          departedCount: document.get("departedCount") as number,
          noticedDateTime: (document.get("noticedDateTime") as Timestamp).toDate().toISOString(),
        })),
      )
      .sort((left, right) => right.noticedDateTime.localeCompare(left.noticedDateTime)),
  };
}

/** 自分のデータを全部消す: `users/{uid}` (その下の `Following`・`Block` を含む) と `publicGuts/{uid}` (その下の投稿と知らせを含む)。冪等 */
export async function deleteMyData({ firestore, uid }: { firestore: Firestore; uid: string }): Promise<void> {
  await Promise.all([
    firestore.recursiveDelete(firestore.collection("users").doc(uid)),
    unpublishGut({ firestore, uid }),
  ]);
}
