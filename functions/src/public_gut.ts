import { randomInt, randomUUID } from "node:crypto";

import { type DocumentSnapshot, type Firestore, Timestamp, type Transaction } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

import {
  currentDailyCount,
  DAILY_COUNT_FIELDS,
  type DailyCount,
  type DailyCountField,
  deleteUserKeepingDailyCounts,
  jstDateString,
  USER_DAILY_AI_CALL_LIMIT,
} from "./ai_call_limit";
import { containsForbiddenGutPostWord, type GeneratedGutPost, keepAllowedGutPosts, MAX_GENERATED_GUT_POSTS } from "./gut_posts";
import type { Food, Master } from "./master";

// 腸の公開・フォロー・うんちの知らせ・通報・ブロック・データの削除 (issue #30)。保存する形は owner が承認した型 (issue #30 の本文) のとおり。
// アプリは Firestore を直接読み書きせず、ここの関数を callable で呼ぶ (index.ts)。アプリにはフォローの ID (followCode) だけを見せ、uid は見せない。

/** うんちの知らせの寿命 (ミリ秒)。24 時間: 「寿命を短くする」(owner の決定) の長さとして agent が決めた (issue #30)。期限を過ぎた知らせは Firestore の TTL が消す */
export const STOOL_NOTICE_LIFETIME_MS = 24 * 60 * 60 * 1000;

/** 公開した時に乱数で作るフォローの ID に使う文字。紛らわしい文字 (0・O・1・I・L) を除いた英大文字と数字。手で入れる時に打ち間違えにくくするため (利用者が選ぶ ID は FOLLOW_CODE_PATTERN) */
const FOLLOW_CODE_CHARACTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

/** 乱数で作るフォローの ID の長さ。8 文字: 31 種類の文字で約 8.5 × 10^11 通りあり、公開する人の数に対して重なりにくく、手で入れられる長さ */
export const FOLLOW_CODE_LENGTH = 8;

/**
 * フォローの ID として受け付ける形 (大文字にそろえた後)。英大文字と数字の 4〜12 文字。
 * 利用者が自分で選ぶ ID (issue #90) と、乱数で作った 8 文字の ID (FOLLOW_CODE_CHARACTERS) の両方が入る。
 * 4 文字: 短い名前を選べる下限で、36^4 ≒ 170 万通りあり総当たりで全部を押さえられない長さ。12 文字: 手で入れて打ち間違えにくい上限。
 * 記号・小文字・かなを入れないのは、ほかの人に見える文字を狭くするため (documents/DIRECTION.md「決めたこと」)。
 * 小文字を区別しないのは、TestFlight のビルド 1.0 (2) が入力を大文字にしてから送るため
 */
const FOLLOW_CODE_PATTERN = /^[A-Z0-9]{4,12}$/;

/**
 * 1 回の公開の間に持てるフォローの ID の数 (今の ID と、前に使っていた ID の合計)。10: 選び直しを試すには足り、
 * 1 人で多くの ID を押さえて、ほかの人が選べる ID を減らせない数。超えた時は公開し直すと数え直す
 */
export const MAX_FOLLOW_CODES_PER_PUBLICATION = 10;

/**
 * フォロー中のタイムラインに、フォローした人 1 人あたり読む投稿の数の上限。30: 1 日に作る投稿 (多くて 8 件) の数日分。
 * 端末が作った投稿を受け取る時 (`submitGutPosts`) は、公開の投稿として残す数の上限にも使う (これより古い投稿はフォロー中に出ないため)
 */
export const FOLLOWING_POSTS_PER_GUT = 30;

/**
 * 端末が作った投稿を受け取る数 (`submitGutPosts`) の、1 人 1 日 (日本時間) の上限。
 * Claude の道で 1 人が 1 日に作れた投稿の数 (呼び出しの上限 10 回 × 1 回の投稿の上限 8 件 = 80 件) と同じにし、公開の投稿の量を前より増やさないため (issue #147)
 */
export const DAILY_SUBMITTED_GUT_POST_LIMIT = USER_DAILY_AI_CALL_LIMIT * MAX_GENERATED_GUT_POSTS;

/**
 * 1 人がフォローできる人の数の上限。5: owner の指定 (issue #154)。フォロー中のタイムラインを開くたびの読み出しが
 * フォローした人の数に比例して増えるため、その費用が増え続けないようにする。数えるのは今も公開していて、今の公開に向けたフォローだけ (`currentFollowings`)
 */
export const MAX_FOLLOWINGS = 5;

/**
 * うんちの知らせ (`noticeStool`) の、1 人 1 日 (日本時間) の上限。5: 1 日のうんちの回数 (多くて 3 回ほど) に余裕を持たせ、
 * 知らせの書き込みと、フォローした人が読む知らせの数を増やし続けさせない数 (agent の案。owner の答え「サーバーの歯止めを足す」。issue #154)
 */
export const DAILY_STOOL_NOTICE_LIMIT = 5;

/**
 * 通報 (`reportGut`) の、1 人 1 日 (日本時間) の上限。20: フォローできる 5 人の投稿をいくつか通報しても足りる数で、
 * 通報の書き込みを増やし続けさせない数 (agent の案。owner の答え「サーバーの歯止めを足す」。issue #154)
 */
export const DAILY_REPORT_LIMIT = 20;

/**
 * フォロー中の画面に、フォローした人 1 人あたり読むうんちの知らせの数の上限。5: issue #154 の本文が「新しい 5 件まで」と決めた数で、
 * 1 人 1 日の知らせの上限 (`DAILY_STOOL_NOTICE_LIMIT`) と同じ。1 日の上限は日本時間の 0 時に戻るため、知らせの寿命 (24 時間) の内側に
 * 最大 2 日ぶん並ぶことがあり、その時は古い分を読まない
 */
export const FOLLOWING_STOOL_NOTICES_PER_GUT = DAILY_STOOL_NOTICE_LIMIT;

/**
 * うんちの形 (アプリの `StoolForm` の rawValue と同じ文字列)。知らせに形を入れる時に受け付ける値で、
 * 保存した知らせが持つため、一度配った値は変えない (アプリの `StoolForm` と同じ決まり)
 */
export const STOOL_FORMS = ["pellets", "hard", "banana", "soft", "watery"] as const;

/** うんちの形の 1 つ */
export type StoolForm = (typeof STOOL_FORMS)[number];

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

/** フォローした人のうんちの知らせ 1 件 (callable `fetchFollowingFeed` の答えの 1 件)。 */
export interface FollowingStoolNotice {
  /** 知らせの ID。アプリは出した知らせの ID を覚えて 2 回出さない */
  id: string;
  /** 旅立った菌の数 */
  departedCount: number;
  /** うんちの形。知らせた人が「うんちの形も知らせる」を入にしていた時だけ入り、それ以外 (切・形を送らない前の版のアプリ) は null (issue #154) */
  form: StoolForm | null;
  /** 知らせた日時 (ISO 8601) */
  noticedDateTime: string;
}

/** フォロー中の画面に出すもの (callable `fetchFollowingFeed` の答え)。 */
export interface FollowingFeed {
  /** フォローしている人のフォローの ID (フォローをやめる操作に使う) */
  followCodes: string[];
  /** フォローしている人の投稿を新しい順に並べたもの。ブロックした人の投稿は入れない */
  posts: FollowingGutPost[];
  /** 期限の内側のうんちの知らせ。ブロックした人の知らせは入れない */
  stoolNotices: FollowingStoolNotice[];
}

/** フォロー中のうんちの知らせだけ (callable `fetchFollowingStoolNotices` の答え)。アプリが前に出た時に投稿まで読まないため (issue #154) */
export type FollowingStoolNotices = Pick<FollowingFeed, "followCodes" | "stoolNotices">;

/** 自分の腸の公開の状態 (callable `fetchMyPublicGut`・`publishGut`・`changeFollowCode` の答え)。 */
export interface MyPublicGut {
  /** 公開していればフォローの ID、していなければ null */
  followCode: string | null;
}

/** フォローの ID を 1 つ作る (乱数)。 */
export function createFollowCode(): string {
  return Array.from({ length: FOLLOW_CODE_LENGTH }, () => FOLLOW_CODE_CHARACTERS[randomInt(FOLLOW_CODE_CHARACTERS.length)]).join("");
}

/** 入れられたフォローの ID を、空白を除いて大文字にそろえる。ID の形 (FOLLOW_CODE_PATTERN) でなければ HttpsError("invalid-argument") を投げる */
export function normalizeFollowCode(value: unknown): string {
  const followCode = typeof value === "string" ? value.replace(/\s/g, "").toUpperCase() : "";
  if (!FOLLOW_CODE_PATTERN.test(followCode)) {
    throw new HttpsError("invalid-argument", "followCode is not a valid follow code");
  }
  return followCode;
}

/**
 * `PublicGut` が今の公開の間に使った全部のフォローの ID (今の ID を含む)。ID を選べるようにする前に書いた文書 (`followCodes` を持たない) は今の ID だけ。
 * 公開し直すと文書ごと作り直すため、前の公開の ID は入らない
 */
function publicationFollowCodes(publicGut: DocumentSnapshot): string[] {
  return (publicGut.get("followCodes") as string[] | undefined) ?? [publicGut.get("followCode") as string];
}

/**
 * `Following`・`PublicGutPost`・`StoolNotice` の文書 `document` が、`publicGut` の今の公開に向けたものかを返す。
 * 公開ごとの ID (`publicationID`) で比べる: 公開し直した人が前の公開のフォローの ID を選び直しても (`changeFollowCode`)、前の公開のフォロワー・投稿・知らせを今の公開のものにしないため。
 * `publicationID` を足す前に公開した `PublicGut` (持たない) は、文書も `publicationID` を持たず、文書のフォローの ID が今の公開の ID のどれかで、
 * `Following` と `StoolNotice` は書いた日時 (フォローした日時・知らせた日時) が今の公開の日時以後かで比べる
 * (その公開のまま前の公開の ID を選び直すと、前の公開のフォロワーと、前の公開をやめた時に消し残った知らせのフォローの ID が一致するため、公開した日時より前の文書を外す。
 * 親を読んだ後に公開し直して同じ ID を選ぶと、新しい公開の投稿と知らせが `publicationID` 付きで書かれるため、`publicationID` を持つ文書は外す)。
 * `PublicGutPost` は日時で比べない: 投稿した日時は AI が作ったその日のタイムラインの時刻で、公開した後に保存した投稿も公開した日時より前の時刻を持つため。
 * そのため前からの公開のまま前の公開の ID を選び直すと、前の公開をやめた時に消し残った投稿は出る (`unpublishGut` が消し切れなかった時だけ)
 */
function belongsToPublication({ document, publicGut }: { document: DocumentSnapshot; publicGut: DocumentSnapshot }): boolean {
  const publicationID = publicGut.get("publicationID") as string | undefined;
  if (publicationID !== undefined) {
    return document.get("publicationID") === publicationID;
  }
  const writtenDateTime = (document.get("followedDateTime") ?? document.get("noticedDateTime")) as Timestamp | undefined;
  return (
    (document.get("publicationID") ?? null) === null &&
    publicationFollowCodes(publicGut).includes(document.get("followCode") as string) &&
    (writtenDateTime === undefined || writtenDateTime.toMillis() >= (publicGut.get("publishedDateTime") as Timestamp).toMillis())
  );
}

/** フォローの ID `followCode` を今の ID か前の ID に持つ `PublicGut` を返す。無ければ undefined。ID は公開した人の間で重ならないため (`changeFollowCode`) 多くて 1 つ */
async function findPublicGut({ firestore, followCode }: { firestore: Firestore; followCode: string }): Promise<DocumentSnapshot | undefined> {
  const [current, previous] = await Promise.all([
    firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1).get(),
    firestore.collection("publicGuts").where("followCodes", "array-contains", followCode).limit(1).get(),
  ]);
  return current.docs[0] ?? previous.docs[0];
}

/** `findPublicGut` の `PublicGut`。無ければ HttpsError("not-found") を投げる */
async function requirePublicGut({ firestore, followCode }: { firestore: Firestore; followCode: string }): Promise<DocumentSnapshot> {
  const publicGut = await findPublicGut({ firestore, followCode });
  if (publicGut === undefined) {
    throw new HttpsError("not-found", "No public gut has this follow code");
  }
  return publicGut;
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
      const [current, sameCode, samePreviousCode] = await Promise.all([
        transaction.get(reference),
        transaction.get(firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1)),
        transaction.get(firestore.collection("publicGuts").where("followCodes", "array-contains", followCode).limit(1)),
      ]);
      if (current.exists) {
        return current.get("followCode") as string;
      }
      if (!sameCode.empty || !samePreviousCode.empty) {
        return null;
      }
      transaction.set(reference, { id: uid, publicationID: randomUUID(), followCode, followCodes: [followCode], publishedDateTime: Timestamp.fromDate(now) });
      return followCode;
    });
    if (published !== null) {
      return { followCode: published };
    }
  }
  throw new HttpsError("aborted", "Could not create a unique follow code");
}

/**
 * 公開中の自分の腸のフォローの ID を、利用者が選んだ `data.followCode` に変え、変えた後の状態を返す (issue #90)。今と同じ ID なら何も変えない (冪等)。
 * 前の ID は同じ公開の間は自分のものとして残す (`followCodes`): 前の ID の招待のリンクとフォローを同じ腸に届け続け、ほかの人に前の ID を使わせないため。
 * 公開し直すと前の ID は手放す (文書ごと作り直す)。
 * ID の形でなければ invalid-argument、公開していなければ failed-precondition、ほかの人が今か前に使っている ID なら already-exists、
 * 1 回の公開で持てる ID の数 (MAX_FOLLOW_CODES_PER_PUBLICATION) を超えるなら resource-exhausted を投げる。
 * 重なりの確かめと書き込みを 1 つの transaction で行い、同じ ID を同時に選んだ 2 人の片方だけが得る
 */
export async function changeFollowCode({ firestore, uid, data }: { firestore: Firestore; uid: string; data: unknown }): Promise<MyPublicGut> {
  const followCode = normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode);
  const reference = firestore.collection("publicGuts").doc(uid);
  return firestore.runTransaction(async (transaction) => {
    const [current, sameCode, samePreviousCode] = await Promise.all([
      transaction.get(reference),
      transaction.get(firestore.collection("publicGuts").where("followCode", "==", followCode).limit(1)),
      transaction.get(firestore.collection("publicGuts").where("followCodes", "array-contains", followCode).limit(1)),
    ]);
    if (!current.exists) {
      throw new HttpsError("failed-precondition", "Your gut is not published");
    }
    if ([...sameCode.docs, ...samePreviousCode.docs].some((document) => document.id !== uid)) {
      throw new HttpsError("already-exists", "This follow code is used by another gut");
    }
    const followCodes = publicationFollowCodes(current);
    if (!followCodes.includes(followCode) && followCodes.length >= MAX_FOLLOW_CODES_PER_PUBLICATION) {
      throw new HttpsError("resource-exhausted", "Too many follow codes in this publication");
    }
    transaction.update(reference, { followCode, followCodes: followCodes.includes(followCode) ? followCodes : [...followCodes, followCode] });
    return { followCode };
  });
}

/**
 * 自分の腸の公開をやめる。`PublicGut` と、その下の `PublicGutPost`・`StoolNotice` を消す。公開していなくても成功する (冪等)。
 * 先に親の `PublicGut` を消し、その後に下の文書を消す: 投稿と知らせの保存 (`savePublishedGutPosts`・`noticeStool`) は親があることを
 * transaction で確かめてから書くため、親を消した後に書かれることはなく、親を消す前に書かれた分は後の削除で消える。
 * 後の削除は、親を消した時刻までに書かれた下の文書だけにし、親を消し直さない: 下を消している間に公開し直した時 (`publishGut`)、
 * 作り直した `PublicGut` と、その後に書かれた投稿と知らせを消さないため (読んだ後に書き直された文書は lastUpdateTime の前提条件で消さない)
 */
export async function unpublishGut({ firestore, uid }: { firestore: Firestore; uid: string }): Promise<void> {
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  // 親を消した時刻: これより後に書かれた下の文書は、公開し直した後の文書
  const unpublishedTime = (await publicGutReference.delete()).writeTime;
  const bulkWriter = firestore.bulkWriter();
  // 消す操作をすべて bulkWriter に入れてから close する (close の後に入れた操作は投げるため)
  await Promise.all([
    ...(await Promise.all(["posts", "stoolNotices"].map((collectionName) => publicGutReference.collection(collectionName).get())))
      .flatMap((snapshot) => snapshot.docs)
      .filter((document) => document.updateTime.valueOf() <= unpublishedTime.valueOf())
      .map((document) =>
        bulkWriter.delete(document.ref, { lastUpdateTime: document.updateTime }).catch((error: { code: number }) => {
          // 9 (FAILED_PRECONDITION): 読んだ後に公開し直した腸の文書として書き直されたため、消さずに残す。
          // 5 (NOT_FOUND): 読んだ後に別の経路 (重なった unpublishGut・期限の TTL) で消えた。消えていることが目的の状態のため成功として扱う
          // (既に無い文書への前提条件付きの削除がどちらの番号を返すかはサーバーが決めるため、両方を受ける)
          if (error.code !== 9 && error.code !== 5) {
            throw error;
          }
        }),
      ),
    bulkWriter.close(),
  ]);
}

/**
 * 公開中の人なら、AI が作った投稿を `PublicGutPost` に保存する。公開していなければ何もしない。公開しているかの確かめと保存を 1 つの transaction で行う (`unpublishGut` の説明)。
 * 投稿を作り始めた日時 (`generationStartedDateTime`) より後に公開し直した人にも保存しない: 公開をやめる前に作り始めた投稿を、公開し直した腸に載せないため
 */
export async function savePublishedGutPosts({
  firestore,
  uid,
  posts,
  generationStartedDateTime,
}: {
  firestore: Firestore;
  uid: string;
  posts: GeneratedGutPost[];
  generationStartedDateTime: Date;
}): Promise<void> {
  if (posts.length === 0) {
    return;
  }
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  await firestore.runTransaction(async (transaction) => {
    const publicGut = await transaction.get(publicGutReference);
    if (!publicGut.exists || (publicGut.get("publishedDateTime") as Timestamp).toMillis() > generationStartedDateTime.getTime()) {
      return;
    }
    for (const post of posts) {
      setPublicGutPost({ transaction, publicGut, post });
    }
  });
}

/** `publicGut` (読んだ `PublicGut`) の公開の投稿として `post` を書く。書くのは `transaction` の中 */
function setPublicGutPost({ transaction, publicGut, post }: { transaction: Transaction; publicGut: DocumentSnapshot; post: GeneratedGutPost }): void {
  transaction.set(publicGut.ref.collection("posts").doc(post.id), {
    id: post.id,
    followCode: publicGut.get("followCode") as string,
    // publicationID を足す前の公開は null (belongsToPublication はフォローの ID で比べる)
    publicationID: (publicGut.get("publicationID") as string | undefined) ?? null,
    authorName: post.authorName,
    authorBacteriumID: post.authorBacteriumID,
    text: post.text,
    postedDateTime: Timestamp.fromDate(new Date(post.postedDateTime)),
  });
}

/** transaction で読んだ、利用者のその日の回数 (`readDailyCount` の答え)。`writeDailyCount` に渡して書く */
interface ReadDailyCount {
  /** 日本時間の日付 (`YYYY-MM-DD`) */
  date: string;
  /** `users/{uid}` の文書 (無ければ exists が false) */
  user: DocumentSnapshot;
  /** その日の回数 (`currentDailyCount`)。null の時は書かない (`currentDailyCount` の説明) */
  count: number | null;
}

/**
 * `transaction` で `users/{uid}` と `aiDailyCounts/{日付}` を読み、`now` の日本時間の日付の `field` の回数を返す。
 * データを全部消す前の回数も数える (`deleteUserKeepingDailyCounts`)。transaction は書く前に読み終える必要があるため、ほかの書き込みより前に呼ぶ
 */
async function readDailyCount({
  firestore,
  transaction,
  uid,
  field,
  now,
}: {
  firestore: Firestore;
  transaction: Transaction;
  uid: string;
  field: DailyCountField;
  now: Date;
}): Promise<ReadDailyCount> {
  const date = jstDateString(now);
  const [user, dailyCounts] = await transaction.getAll(firestore.collection("users").doc(uid), firestore.collection("aiDailyCounts").doc(date));
  return { date, user, count: currentDailyCount({ user, dailyCounts, field, uid, date }) };
}

/** `transaction` で、`readDailyCount` で読んだ日の `field` の回数を `count` にする。`users/{uid}` が無ければ作る (createdDateTime を入れる) */
function writeDailyCount({
  transaction,
  daily,
  uid,
  field,
  count,
  now,
}: {
  transaction: Transaction;
  daily: ReadDailyCount;
  uid: string;
  field: DailyCountField;
  count: number;
  now: Date;
}): void {
  transaction.set(
    daily.user.ref,
    {
      id: uid,
      [field.userField]: { date: daily.date, count } satisfies DailyCount,
      ...(daily.user.exists ? {} : { createdDateTime: Timestamp.fromDate(now) }),
    },
    { merge: true },
  );
}

/** 端末が作った投稿を受け取った結果 (callable `submitGutPosts` の答え)。 */
export interface SubmittedGutPostsResult {
  /** 公開の投稿に保存した数。公開していない・1 日の上限に達した・どの投稿も検査を通らなかった時は 0 */
  savedCount: number;
}

/**
 * 腸を公開している人の端末が Private Cloud Compute で作った投稿 (data の `posts`) を受け取り、公開の投稿 (`PublicGutPost`) に保存する (issue #147)。
 * Claude の答えと同じ検査 (`keepAllowedGutPosts`) を通った投稿だけを、1 回に `MAX_GENERATED_GUT_POSTS` 件まで、`now` から 1 分ずつ前の日時で保存する。
 * 保存しない時: 公開していない、その日 (日本時間) に保存した数が `DAILY_SUBMITTED_GUT_POST_LIMIT` に達した (上限までの分だけ保存する。
 * データを全部消す前に保存した数も数える。`deleteUserKeepingDailyCounts`)。
 * 公開しているかの確かめ・その日の数の読み書き・保存を 1 つの transaction で行う (`unpublishGut` の説明)。`users/{uid}` が無ければ作る (createdDateTime を入れる)。
 * 保存した後、新しい順で `FOLLOWING_POSTS_PER_GUT` 件より古い公開の投稿を消す (通報された投稿の本文は `Report` に写してあるため、消しても読める)。
 * 冪等ではない: 同じ投稿を 2 回送ると、別の ID で 2 回保存し、2 回数える
 */
export async function submitGutPosts({
  firestore,
  uid,
  data,
  master,
  now,
}: {
  firestore: Firestore;
  uid: string;
  data: unknown;
  master: Master;
  now: Date;
}): Promise<SubmittedGutPostsResult> {
  const posts = keepAllowedGutPosts({ answer: data, bacteria: master.bacteria, foods: master.foods, now });
  if (posts.length === 0) {
    return { savedCount: 0 };
  }
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  const savedCount = await firestore.runTransaction(async (transaction) => {
    const publicGut = await transaction.get(publicGutReference);
    if (!publicGut.exists) {
      return 0;
    }
    const daily = await readDailyCount({ firestore, transaction, uid, field: DAILY_COUNT_FIELDS.submittedGutPosts, now });
    if (daily.count === null) {
      return 0;
    }
    const savingPosts = posts.slice(0, Math.max(0, DAILY_SUBMITTED_GUT_POST_LIMIT - daily.count));
    for (const post of savingPosts) {
      setPublicGutPost({ transaction, publicGut, post });
    }
    if (savingPosts.length > 0) {
      writeDailyCount({ transaction, daily, uid, field: DAILY_COUNT_FIELDS.submittedGutPosts, count: daily.count + savingPosts.length, now });
    }
    return savingPosts.length;
  });
  if (savedCount > 0) {
    const batch = firestore.batch();
    for (const document of (await publicGutReference.collection("posts").orderBy("postedDateTime", "desc").offset(FOLLOWING_POSTS_PER_GUT).get()).docs) {
      batch.delete(document.ref);
    }
    await batch.commit();
  }
  return { savedCount };
}

/**
 * 公開中の人のうんちを知らせる (`StoolNotice` を 1 件足す)。保存するのは旅立った菌の数と日時と、data の `form` があればうんちの形 (`STOOL_FORMS`) で、
 * 形は知らせた人が「うんちの形も知らせる」を入にした時だけアプリが送る (issue #154)。
 * 何もしない時: 公開していない、その日 (日本時間) の知らせが `DAILY_STOOL_NOTICE_LIMIT` 件に達した (データを全部消す前の知らせも数える)。
 * 上限で断らずに何もしないのは、配った版のアプリが失敗を見ずに呼ぶため。
 * 公開しているかの確かめ・その日の数の読み書き・保存を 1 つの transaction で行う (`unpublishGut` の説明)。
 * 旅立った菌の数が範囲の外か、形が `STOOL_FORMS` に無ければ HttpsError("invalid-argument") を投げる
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
  const request = (data ?? {}) as { departedCount?: unknown; form?: unknown };
  const departedCount = request.departedCount;
  if (typeof departedCount !== "number" || !Number.isInteger(departedCount) || departedCount < 0 || departedCount > maxDepartedCount) {
    throw new HttpsError("invalid-argument", "departedCount must be an integer within the limit");
  }
  const form = request.form ?? null;
  if (form !== null && !STOOL_FORMS.includes(form as StoolForm)) {
    throw new HttpsError("invalid-argument", "form must be null or a stool form");
  }
  const publicGutReference = firestore.collection("publicGuts").doc(uid);
  const noticeReference = publicGutReference.collection("stoolNotices").doc();
  await firestore.runTransaction(async (transaction) => {
    const publicGut = await transaction.get(publicGutReference);
    if (!publicGut.exists) {
      return;
    }
    const daily = await readDailyCount({ firestore, transaction, uid, field: DAILY_COUNT_FIELDS.stoolNotices, now });
    if (daily.count === null || daily.count >= DAILY_STOOL_NOTICE_LIMIT) {
      return;
    }
    transaction.set(noticeReference, {
      id: noticeReference.id,
      followCode: publicGut.get("followCode") as string,
      // publicationID を足す前の公開は null (belongsToPublication はフォローの ID で比べる)
      publicationID: (publicGut.get("publicationID") as string | undefined) ?? null,
      departedCount,
      form,
      noticedDateTime: Timestamp.fromDate(now),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + STOOL_NOTICE_LIFETIME_MS)),
    });
    writeDailyCount({ transaction, daily, uid, field: DAILY_COUNT_FIELDS.stoolNotices, count: daily.count + 1, now });
  });
}

/**
 * 利用者のフォロー (`users/{uid}/following` の文書) のうち、相手が今も公開していて今の公開に向けたもの (`belongsToPublication`) を、
 * 相手の `PublicGut` と組にしてフォローした日時の新しい順に返す。`publicGuts` は `followings` と同じ順の、相手の `PublicGut` の文書 (無ければ exists が false)。
 * 公開をやめた人・公開し直した人へのフォローはフォロー中の画面に出ず、利用者がやめる操作も出ないため、フォローの数の上限 (`MAX_FOLLOWINGS`) に数えない
 */
function currentFollowings({
  followings,
  publicGuts,
}: {
  followings: DocumentSnapshot[];
  publicGuts: DocumentSnapshot[];
}): { following: DocumentSnapshot; publicGut: DocumentSnapshot }[] {
  return followings
    .map((following, index) => ({ following, publicGut: publicGuts[index] }))
    .filter(({ following, publicGut }) => publicGut.exists && belongsToPublication({ document: following, publicGut }))
    .sort((left, right) => (right.following.get("followedDateTime") as Timestamp).toMillis() - (left.following.get("followedDateTime") as Timestamp).toMillis());
}

/**
 * フォローの ID の人をフォローする。自分の腸はフォローできない (HttpsError("invalid-argument"))。フォロー済みなら日時を変えない (冪等)。
 * 今の公開に向けたフォローが既に `MAX_FOLLOWINGS` 人ある時は、新しい人をフォローしない (HttpsError("resource-exhausted"))。フォロー済みの人をフォローし直すのは数を増やさないため断らない。
 * `Following` にフォローした時の相手の今のフォローの ID も置く: 相手が公開をやめて `PublicGut` が消えた後でも、その ID でフォローをやめられるようにするため。
 * フォローした公開の ID (`publicationID`) も置く: 公開し直した人を前のフォロワーに見せないため (`fetchFollowingFeed`)。公開し直した人をフォローし直した時は、ID と日時を新しくする。
 * 相手が ID を選び直した後は、前の ID でもフォローできる (`changeFollowCode`)。
 * ブロックした人はフォローできない (HttpsError("invalid-argument"))
 */
export async function followGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const followedPublicGut = await requirePublicGut({ firestore, followCode: normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode) });
  const followedUID = followedPublicGut.id;
  // 前の ID (前の招待のリンク) でフォローした時も、今の ID を置く (フォロー中の画面に今の ID を出すため)
  const followCode = followedPublicGut.get("followCode") as string;
  // publicationID を足す前の公開は null (belongsToPublication はフォローの ID で比べる)
  const publicationID = (followedPublicGut.get("publicationID") as string | undefined) ?? null;
  if (followedUID === uid) {
    throw new HttpsError("invalid-argument", "You cannot follow your own gut");
  }
  const userReference = firestore.collection("users").doc(uid);
  const reference = userReference.collection("following").doc(followedUID);
  await firestore.runTransaction(async (transaction) => {
    const [current, block] = await transaction.getAll(reference, userReference.collection("blocks").doc(followedUID));
    if (block.exists) {
      throw new HttpsError("invalid-argument", "You cannot follow a gut you blocked");
    }
    const isFollowing = current.exists && belongsToPublication({ document: current, publicGut: followedPublicGut });
    if (isFollowing && current.get("followCode") === followCode) {
      return;
    }
    if (!isFollowing) {
      const otherFollowings = (await transaction.get(userReference.collection("following"))).docs.filter((following) => following.id !== followedUID);
      if (
        currentFollowings({
          followings: otherFollowings,
          publicGuts:
            otherFollowings.length === 0 ? [] : await transaction.getAll(...otherFollowings.map((following) => firestore.collection("publicGuts").doc(following.id))),
        }).length >= MAX_FOLLOWINGS
      ) {
        throw new HttpsError("resource-exhausted", "You cannot follow more guts");
      }
    }
    transaction.set(reference, { id: followedUID, followCode, publicationID, followedDateTime: Timestamp.fromDate(now) });
  });
}

/**
 * フォローの ID の人のフォローをやめる。今その ID (同じ公開の間に前に使っていた ID を含む) で公開している人へのフォローと、その ID でフォローした `Following` (相手が公開をやめた後も残る) の両方を消す。
 * フォローしていなくても成功する (冪等)
 */
export async function unfollowGut({ firestore, uid, data }: { firestore: Firestore; uid: string; data: unknown }): Promise<void> {
  const followCode = normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode);
  const followingCollection = firestore.collection("users").doc(uid).collection("following");
  const [publicGut, followingSnapshot] = await Promise.all([
    findPublicGut({ firestore, followCode }),
    followingCollection.where("followCode", "==", followCode).get(),
  ]);
  const batch = firestore.batch();
  for (const document of [...(publicGut === undefined ? [] : [publicGut]), ...followingSnapshot.docs]) {
    batch.delete(followingCollection.doc(document.id));
  }
  await batch.commit();
}

/** フォローの ID の人をブロックする (`Block`)。フォローしていればフォローもやめる。ブロック済みなら日時を変えない (冪等) */
export async function blockGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const blockedUID = (await requirePublicGut({ firestore, followCode: normalizeFollowCode((data as { followCode?: unknown } | null)?.followCode) })).id;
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

/**
 * フォローの ID の人か、その人の投稿を通報する (`Report` を 1 件足す)。投稿の ID は、その人の公開の投稿にある時だけ受け付ける。
 * 投稿を通報した時は、その時の本文を `reportedPostText` に写す (公開の投稿は古いものから消すため。`submitGutPosts`)。
 * その日 (日本時間) の通報が `DAILY_REPORT_LIMIT` 件に達していれば (データを全部消す前の通報も数える) HttpsError("resource-exhausted") を投げる。
 * その日の数の読み書きと保存を 1 つの transaction で行う
 */
export async function reportGut({ firestore, uid, data, now }: { firestore: Firestore; uid: string; data: unknown; now: Date }): Promise<void> {
  const request = (data ?? {}) as { followCode?: unknown; postID?: unknown };
  const reportedUID = (await requirePublicGut({ firestore, followCode: normalizeFollowCode(request.followCode) })).id;
  const postID = request.postID ?? null;
  let reportedPostText: string | null = null;
  if (postID !== null) {
    if (typeof postID !== "string" || postID.length === 0 || postID.includes("/")) {
      throw new HttpsError("invalid-argument", "postID must be null or a post ID");
    }
    const post = await firestore.collection("publicGuts").doc(reportedUID).collection("posts").doc(postID).get();
    if (!post.exists) {
      throw new HttpsError("not-found", "No post has this ID");
    }
    reportedPostText = post.get("text") as string;
  }
  const reference = firestore.collection("reports").doc();
  await firestore.runTransaction(async (transaction) => {
    const daily = await readDailyCount({ firestore, transaction, uid, field: DAILY_COUNT_FIELDS.reports, now });
    if (daily.count === null || daily.count >= DAILY_REPORT_LIMIT) {
      throw new HttpsError("resource-exhausted", "You cannot report more today");
    }
    transaction.set(reference, {
      id: reference.id,
      reporterUID: uid,
      reportedUID,
      reportedPostID: postID,
      reportedPostText,
      reportedDateTime: Timestamp.fromDate(now),
    });
    writeDailyCount({ transaction, daily, uid, field: DAILY_COUNT_FIELDS.reports, count: daily.count + 1, now });
  });
}

/**
 * 利用者がフォローしている人のうち、ブロックしていなくて今の公開に向けたフォロー (`currentFollowings`) の人の `PublicGut` を、
 * フォローした日時の新しい順に `MAX_FOLLOWINGS` 人まで返す (上限を足す前に多くフォローしていた人の読み出しも増やさないため)。
 * 公開し直した人 (`Following` が今の公開に向けたものでない人。`belongsToPublication`) はフォローしていないものとして扱う
 * (公開し直しても前のフォロワーを引き継がない。documents/DIRECTION.md「決めたこと」)
 */
async function readFollowedPublicGuts({ firestore, uid }: { firestore: Firestore; uid: string }): Promise<DocumentSnapshot[]> {
  const userReference = firestore.collection("users").doc(uid);
  const [followingSnapshot, blocksSnapshot] = await Promise.all([
    userReference.collection("following").get(),
    userReference.collection("blocks").get(),
  ]);
  const blockedUIDs = new Set(blocksSnapshot.docs.map((document) => document.id));
  const followings = followingSnapshot.docs.filter((following) => !blockedUIDs.has(following.id));
  return currentFollowings({
    followings,
    publicGuts: followings.length === 0 ? [] : await firestore.getAll(...followings.map((following) => firestore.collection("publicGuts").doc(following.id))),
  })
    .slice(0, MAX_FOLLOWINGS)
    .map(({ publicGut }) => publicGut);
}

/**
 * `publicGuts` (`readFollowedPublicGuts` の答え) の人の、期限の内側のうんちの知らせを、知らせた日時の新しい順に返す。読むのは 1 人あたり新しい
 * `FOLLOWING_STOOL_NOTICES_PER_GUT` 件まで (期限は知らせた日時から決まった長さのため、期限の新しい順が知らせた日時の新しい順と同じ)。
 * 今の公開に向けて保存した知らせだけを入れる: 親と下の文書を別々に読むため、親を読んだ後・下を読む前に公開し直して書かれた知らせを、前のフォロワーに見せないため
 */
async function readFollowingStoolNotices({ publicGuts, now }: { publicGuts: DocumentSnapshot[]; now: Date }): Promise<FollowingStoolNotice[]> {
  return (
    await Promise.all(
      publicGuts.map(async (publicGut) =>
        (
          await publicGut.ref
            .collection("stoolNotices")
            .where("expireDateTime", ">", Timestamp.fromDate(now))
            .orderBy("expireDateTime", "desc")
            .limit(FOLLOWING_STOOL_NOTICES_PER_GUT)
            .get()
        ).docs
          .filter((document) => belongsToPublication({ document, publicGut }))
          .map((document) => ({
            id: document.id,
            departedCount: document.get("departedCount") as number,
            // 形を足す前の知らせは form を持たない
            form: (document.get("form") as StoolForm | null | undefined) ?? null,
            noticedDateTime: (document.get("noticedDateTime") as Timestamp).toDate().toISOString(),
          })),
      ),
    )
  )
    .flat()
    .sort((left, right) => right.noticedDateTime.localeCompare(left.noticedDateTime));
}

/**
 * フォロー中の画面に出すものを返す。ブロックした人と、公開をやめた人の投稿と知らせは入れない。読むのは `readFollowedPublicGuts` の人だけ。
 * 同じ公開の間に ID を選び直した人は、前の ID でフォローした人にも出す。答えのフォローの ID は今の ID にする。
 * 投稿も、今の公開に向けて保存したものだけを入れる (`readFollowingStoolNotices` の説明と同じ理由)。
 * 投稿に含めてはいけない語 (`FORBIDDEN_GUT_POST_WORDS`) を含む投稿も入れない: 語を足す前に保存した投稿 (菌の個数「n 匹」を書いたもの等。issue #121) を出さないため。
 * `foods` の名前の中の禁止する語は、投稿を作る時 (`keepAllowedGutPosts`) と同じく数えない (issue #127)
 */
export async function fetchFollowingFeed({
  firestore,
  uid,
  foods,
  now,
}: {
  firestore: Firestore;
  uid: string;
  foods: Food[];
  now: Date;
}): Promise<FollowingFeed> {
  const publicGuts = await readFollowedPublicGuts({ firestore, uid });
  const [postsSnapshots, stoolNotices] = await Promise.all([
    Promise.all(publicGuts.map((publicGut) => publicGut.ref.collection("posts").orderBy("postedDateTime", "desc").limit(FOLLOWING_POSTS_PER_GUT).get())),
    readFollowingStoolNotices({ publicGuts, now }),
  ]);
  return {
    followCodes: publicGuts.map((publicGut) => publicGut.get("followCode") as string),
    posts: publicGuts
      .flatMap((publicGut, index) =>
        postsSnapshots[index].docs
          .filter(
            (document) =>
              belongsToPublication({ document, publicGut }) &&
              !containsForbiddenGutPostWord({ text: document.get("text") as string, authorName: document.get("authorName") as string, foods }),
          )
          .map((document) => ({
            id: document.id,
            followCode: publicGut.get("followCode") as string,
            authorName: document.get("authorName") as string,
            authorBacteriumID: document.get("authorBacteriumID") as string,
            text: document.get("text") as string,
            postedDateTime: (document.get("postedDateTime") as Timestamp).toDate().toISOString(),
          })),
      )
      .sort((left, right) => right.postedDateTime.localeCompare(left.postedDateTime))
      .slice(0, FOLLOWING_FEED_LIMIT),
    stoolNotices,
  };
}

/**
 * フォローしている人のフォローの ID と、期限の内側のうんちの知らせだけを返す (`fetchFollowingFeed` から投稿を除いたもの)。
 * アプリが前に出た時に、投稿まで読まずに知らせだけを読むため (owner の答え「アプリの読み出しを減らす」。issue #154)。
 * `isInMaintenance` が true の時は知らせを読まず、空の知らせとフォローの ID だけを返す: メンテナンス中も、腸の公開とフォローの画面が
 * フォローの ID の一覧を読んで「フォローをやめる」(メンテナンス中にも通す `unfollowGut`) を出せるようにし、知らせの読み出しの費用は止めるため
 */
export async function fetchFollowingStoolNotices({
  firestore,
  uid,
  now,
  isInMaintenance,
}: {
  firestore: Firestore;
  uid: string;
  now: Date;
  isInMaintenance: boolean;
}): Promise<FollowingStoolNotices> {
  const publicGuts = await readFollowedPublicGuts({ firestore, uid });
  return {
    followCodes: publicGuts.map((publicGut) => publicGut.get("followCode") as string),
    stoolNotices: isInMaintenance ? [] : await readFollowingStoolNotices({ publicGuts, now }),
  };
}

/**
 * 自分のデータを全部消す: `users/{uid}` (その下の `Following`・`Block` を含む) と `publicGuts/{uid}` (その下の投稿と知らせを含む)。冪等。
 * `User` を消す時に、その日の回数 (AI の呼び出し・受け取った投稿・うんちの知らせ・通報) を `aiDailyCounts/{日付}` に移す (`deleteUserKeepingDailyCounts`): 消した後も同じ利用者の 1 人 1 日の上限を数え続け、
 * データを消すたびに回数を戻して上限をすり抜けさせないため (`reserveAICall`・`submitGutPosts` 等。documents/DIRECTION.md「決めたこと」)
 */
export async function deleteMyData({ firestore, uid, now }: { firestore: Firestore; uid: string; now: Date }): Promise<void> {
  const userReference = firestore.collection("users").doc(uid);
  await deleteUserKeepingDailyCounts({ firestore, uid, now });
  // 下のコレクションだけを消し、親は消し直さない: 回数を移した後に予約が作り直した User (その回数を持つ) を消さないため
  await Promise.all([
    firestore.recursiveDelete(userReference.collection("following")),
    firestore.recursiveDelete(userReference.collection("blocks")),
    unpublishGut({ firestore, uid }),
  ]);
}
