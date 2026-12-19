import { getApps, initializeApp } from "firebase-admin/app";
import { type DocumentReference, FieldPath, type Firestore, getFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeEach, describe, expect, it } from "vitest";

import { GLOBAL_DAILY_AI_CALL_LIMIT, USER_DAILY_AI_CALL_LIMIT, reserveAICall } from "../../src/ai_call_limit";
import { generateGutPosts } from "../../src/gut_posts";
import { MAX_GENERATED_GUT_POSTS } from "../../src/gut_posts";
import {
  DAILY_REPORT_LIMIT,
  DAILY_STOOL_NOTICE_LIMIT,
  DAILY_SUBMITTED_GUT_POST_LIMIT,
  FOLLOWING_POSTS_PER_GUT,
  FOLLOWING_STOOL_NOTICES_PER_GUT,
  MAX_FOLLOW_CODES_PER_PUBLICATION,
  MAX_FOLLOWINGS,
  STOOL_NOTICE_LIFETIME_MS,
  blockGut,
  changeFollowCode,
  deleteMyData,
  fetchMyPublicGut,
  fetchFollowingFeed,
  fetchFollowingStoolNotices,
  followGut,
  noticeStool,
  publishGut,
  reportGut,
  savePublishedGutPosts,
  submitGutPosts,
  unfollowGut,
  unpublishGut,
} from "../../src/public_gut";
import { createTestAICallDependencies } from "../support/ai_call_dependencies";
import { TEST_MASTER } from "../support/master";

// firebase emulators:exec (package.json の test:emulator) の中で実行する (FIRESTORE_EMULATOR_HOST が入る)。
// 公開・フォロー・知らせ・通報・ブロック・削除と、AI の呼び出しの回数の予約を、Firestore の Emulator で確かめる。

const app = getApps()[0] ?? initializeApp({ projectId: "demo-kingram" });
const firestore = getFirestore(app);
const now = new Date("2026-12-05T12:00:00Z");

/** Firestore の Emulator のデータを全部消す */
async function clearFirestore(): Promise<void> {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/demo-kingram/databases/(default)/documents`, {
    method: "DELETE",
  });
}

/** `path` の下の文書の ID を並べる */
async function documentIDs(path: string): Promise<string[]> {
  return (await firestore.collection(path).get()).docs.map((document) => document.id);
}

beforeEach(async () => {
  await clearFirestore();
});

describe("reserveAICall", () => {
  it("1 人 1 日の上限まで予約でき、上限を超えると断る。users と aiDailyCounts に回数が残る", async () => {
    for (let index = 0; index < USER_DAILY_AI_CALL_LIMIT; index++) {
      expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(true);
    }
    expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(false);
    const user = (await firestore.doc("users/alice").get()).data();
    expect(user).toMatchObject({ id: "alice", dailyAICall: { date: "2026-12-05", count: USER_DAILY_AI_CALL_LIMIT } });
    expect(user?.createdDateTime).toBeInstanceOf(Timestamp);
    const dailyCount = (await firestore.doc("aiDailyCounts/2026-12-05").get()).data();
    expect(dailyCount).toEqual({ id: "2026-12-05", count: USER_DAILY_AI_CALL_LIMIT, expireDateTime: expect.any(Timestamp) });
    // 期限は次の日の日本時間の 0 時
    expect((dailyCount?.expireDateTime as Timestamp).toDate().toISOString()).toBe("2026-12-05T15:00:00.000Z");
  });

  it("その日の上限まで呼んだ利用者は、データを全部消した後も同じ日は断られる。ほかの利用者は予約できる", async () => {
    for (let index = 0; index < USER_DAILY_AI_CALL_LIMIT; index++) {
      await reserveAICall({ firestore, uid: "alice", now });
    }
    await deleteMyData({ firestore, uid: "alice", now });
    expect((await firestore.doc("users/alice").get()).exists).toBe(false);
    expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(false);
    expect(await reserveAICall({ firestore, uid: "bob", now })).toBe(true);
  });

  it("データを全部消す途中 (User を消して回数を移した後) に予約しても、その回数は消えず、上限を超えて予約できない", async () => {
    for (let index = 0; index < USER_DAILY_AI_CALL_LIMIT - 1; index++) {
      await reserveAICall({ firestore, uid: "alice", now });
    }
    // User を消した後、下のコレクションを消す前に予約が入る順を決めて再現する
    let reservedDuringDeletion: Promise<boolean> | undefined;
    await deleteMyData({
      firestore: new Proxy(firestore, {
        get(target, property) {
          if (property === "recursiveDelete") {
            return async (...arguments_: Parameters<typeof firestore.recursiveDelete>) => {
              await (reservedDuringDeletion ??= reserveAICall({ firestore: target, uid: "alice", now }));
              return target.recursiveDelete(...arguments_);
            };
          }
          const value = Reflect.get(target, property, target);
          return typeof value === "function" ? value.bind(target) : value;
        },
      }),
      uid: "alice",
      now,
    });
    expect(await reservedDuringDeletion).toBe(true);
    expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(false);
  });

  it("前の日の回数だけを持つ利用者がデータを全部消しても、回数を移さない (uid を前の日の文書に残さない)", async () => {
    await reserveAICall({ firestore, uid: "alice", now: new Date(now.getTime() - 24 * 60 * 60 * 1000) });
    await deleteMyData({ firestore, uid: "alice", now });
    expect((await firestore.doc("aiDailyCounts/2026-12-04").get()).get("deletedUserCounts")).toBeUndefined();
    expect((await firestore.doc("aiDailyCounts/2026-12-05").get()).exists).toBe(false);
  });

  it("消し始めた後に 0 時をまたぎ、次の日の回数を持つ User を消す時は、次の日の文書に移し、次の日の予約で数える", async () => {
    const nextDay = new Date(now.getTime() + 24 * 60 * 60 * 1000);
    for (let index = 0; index < USER_DAILY_AI_CALL_LIMIT; index++) {
      await reserveAICall({ firestore, uid: "alice", now: nextDay });
    }
    // 消し始めた時の時刻 (now) は前の日のまま
    await deleteMyData({ firestore, uid: "alice", now });
    expect(await reserveAICall({ firestore, uid: "alice", now: nextDay })).toBe(false);
  });

  it("同じ日に 2 回データを全部消しても、移した回数は小さくならない", async () => {
    for (let index = 0; index < 3; index++) {
      await reserveAICall({ firestore, uid: "alice", now });
    }
    await deleteMyData({ firestore, uid: "alice", now });
    // 移した後に、前の回数より小さい回数の User が残った状態で消す (重なった削除が古い回数を持っていた時)
    await firestore.doc("users/alice").set({ id: "alice", dailyAICall: { date: "2026-12-05", count: 1 } });
    await deleteMyData({ firestore, uid: "alice", now });
    expect((await firestore.doc("aiDailyCounts/2026-12-05").get()).get(new FieldPath("deletedUserCounts", "alice"))).toBe(3);
  });

  it("データを全部消して回数を移した文書には、その日の次の日の日本時間の 0 時の期限が書かれる (予約が書いていない文書でも)", async () => {
    await firestore.doc("users/alice").set({ id: "alice", dailyAICall: { date: "2026-12-05", count: 3 } });
    await deleteMyData({ firestore, uid: "alice", now });
    const dailyCount = await firestore.doc("aiDailyCounts/2026-12-05").get();
    expect(dailyCount.get(new FieldPath("deletedUserCounts", "alice"))).toBe(3);
    expect((dailyCount.get("expireDateTime") as Timestamp).toDate().toISOString()).toBe("2026-12-05T15:00:00.000Z");
  });

  it("消し始めた後に 0 時をまたいで次の日の文書に回数を移す時は、消し始めた日ではなく次の日の期限が書かれる", async () => {
    await firestore.doc("users/alice").set({ id: "alice", dailyAICall: { date: "2026-12-06", count: 3 } });
    // 消し始めた時の時刻 (now) は前の日のまま
    await deleteMyData({ firestore, uid: "alice", now });
    const dailyCount = await firestore.doc("aiDailyCounts/2026-12-06").get();
    expect(dailyCount.get(new FieldPath("deletedUserCounts", "alice"))).toBe(3);
    expect((dailyCount.get("expireDateTime") as Timestamp).toDate().toISOString()).toBe("2026-12-06T15:00:00.000Z");
  });

  it("上限の 1 つ手前でデータを全部消した利用者は、消した後に 1 回だけ予約できる", async () => {
    for (let index = 0; index < USER_DAILY_AI_CALL_LIMIT - 1; index++) {
      await reserveAICall({ firestore, uid: "alice", now });
    }
    await deleteMyData({ firestore, uid: "alice", now });
    expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(true);
    expect(await reserveAICall({ firestore, uid: "alice", now })).toBe(false);
  });

  it("全体の 1 日の上限に達していると、初めての利用者も断る", async () => {
    await firestore.doc("aiDailyCounts/2026-12-05").set({ id: "2026-12-05", count: GLOBAL_DAILY_AI_CALL_LIMIT });
    expect(await reserveAICall({ firestore, uid: "bob", now })).toBe(false);
    expect((await firestore.doc("users/bob").get()).exists).toBe(false);
  });

  // 上限 + 1 件: 上限を 1 件超える同時の予約が 1 件だけ断られることを確かめる最小の数
  // 30 秒: Firestore の Emulator は同じ文書への同時の transaction を順に再試行させ、CI の runner で 16 件が 5 秒を超えた (run 47509655188)
  it("同時の予約でも、1 人 1 日の上限を超えて予約しない", async () => {
    expect(
      (await Promise.all(Array.from({ length: USER_DAILY_AI_CALL_LIMIT + 1 }, () => reserveAICall({ firestore, uid: "carol", now })))).filter(
        Boolean,
      ),
    ).toHaveLength(USER_DAILY_AI_CALL_LIMIT);
  }, 30_000);
});

describe("公開の投稿の保存", () => {
  const answer = {
    posts: [{ authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido", authorBacteriumID: "bacterium:test:bifido", text: "ごぼう きた" }],
  };
  const data = { meals: [{ foodName: "ごぼう", grams: null }], walkMinutes: 0, stool: null };

  it("公開中の人の投稿を作ると PublicGutPost が足される", async () => {
    await publishGut({ firestore, uid: "alice", now });
    const result = await generateGutPosts({
      uid: "alice",
      data,
      dependencies: createTestAICallDependencies({ answer }),
      savePublishedGutPosts: (uid, posts, generationStartedDateTime) =>
        savePublishedGutPosts({ firestore, uid, posts, generationStartedDateTime }),
    });
    const posts = (await firestore.collection("publicGuts/alice/posts").get()).docs.map((document) => document.data());
    expect(posts).toHaveLength(1);
    expect(posts[0]).toMatchObject({
      id: result.status === "ok" ? result.posts[0].id : "",
      authorName: "ビフィズス菌@意識高い系",
      authorBacteriumID: "bacterium:test:bifido",
      text: "ごぼう きた",
    });
    expect(Object.keys(posts[0]).sort()).toEqual(["authorBacteriumID", "authorName", "followCode", "id", "postedDateTime", "publicationID", "text"]);
    // 保存した時の公開のフォローの ID (公開し直した後の世代の投稿を前のフォロワーに出さないため)
    expect(posts[0].followCode).toBe((await firestore.doc("publicGuts/alice").get()).get("followCode"));
  });

  it("公開していない人の投稿を作っても PublicGutPost は足されない", async () => {
    await generateGutPosts({
      uid: "bob",
      data,
      dependencies: createTestAICallDependencies({ answer }),
      savePublishedGutPosts: (uid, posts, generationStartedDateTime) =>
        savePublishedGutPosts({ firestore, uid, posts, generationStartedDateTime }),
    });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
  });
});

describe("端末が作った投稿の受け取り (submitGutPosts。issue #147)", () => {
  /** 検査を通る投稿 1 件。`text` だけ変える */
  function allowedPost(text: string) {
    return { authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido", authorBacteriumID: "bacterium:test:bifido", text };
  }

  /** `uid` の公開の投稿の本文を、新しい順に返す */
  async function publicPostTexts(uid: string): Promise<string[]> {
    return (await firestore.collection(`publicGuts/${uid}/posts`).orderBy("postedDateTime", "desc").get()).docs.map((document) => document.get("text") as string);
  }

  it("公開中の人が送った投稿を保存し、フォローした人のフォロー中に並ぶ", async () => {
    const { followCode } = await publishGut({ firestore, uid: "bob", now });
    await followGut({ firestore, uid: "alice", data: { followCode }, now });
    expect(
      await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("ごぼう きた"), allowedPost("納豆 うまい")] }, master: TEST_MASTER, now }),
    ).toEqual({ savedCount: 2 });
    expect(Object.keys((await firestore.collection("publicGuts/bob/posts").get()).docs[0].data()).sort()).toEqual([
      "authorBacteriumID",
      "authorName",
      "followCode",
      "id",
      "postedDateTime",
      "publicationID",
      "text",
    ]);
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).posts.map((post) => [post.text, post.followCode, post.postedDateTime])).toEqual([
      ["ごぼう きた", followCode, now.toISOString()],
      ["納豆 うまい", followCode, new Date(now.getTime() - 60 * 1000).toISOString()],
    ]);
  });

  it("腸を公開していない人の投稿は保存せず、PublicGut も作らない", async () => {
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("ごぼう きた")] }, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
  });

  it("公開をやめた後に送った投稿は保存しない", async () => {
    await publishGut({ firestore, uid: "bob", now });
    await unpublishGut({ firestore, uid: "bob" });
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("ごぼう きた")] }, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
  });

  it("禁止する語を含む・同梱の一覧に無い菌の ID・長すぎる・空・形の違う投稿は保存せず、似ているが通る投稿は保存する", async () => {
    await publishGut({ firestore, uid: "bob", now });
    expect(
      await submitGutPosts({
        firestore,
        uid: "bob",
        data: {
          posts: [
            allowedPost("宿主の便秘が心配"),
            allowedPost("宿主の便り うれしい"),
            { ...allowedPost("知らない菌です"), authorBacteriumID: "bacterium:test:unknown" },
            { ...allowedPost("乳酸菌です"), authorBacteriumID: "bacterium:test:lacto" },
            allowedPost("あ".repeat(141)),
            allowedPost("い".repeat(140)),
            allowedPost("   "),
            { ...allowedPost("名前が大文字"), authorHandle: "Bifido" },
            "投稿ではない文字列",
          ],
        },
        master: TEST_MASTER,
        now,
      }),
    ).toEqual({ savedCount: 3 });
    expect((await publicPostTexts("bob")).sort()).toEqual(["い".repeat(140), "乳酸菌です", "宿主の便り うれしい"].sort());
  });

  it(`1 回に保存するのは ${MAX_GENERATED_GUT_POSTS} 件まで。posts が配列でない時は何も保存しない`, async () => {
    await publishGut({ firestore, uid: "bob", now });
    expect(
      await submitGutPosts({
        firestore,
        uid: "bob",
        data: { posts: Array.from({ length: MAX_GENERATED_GUT_POSTS + 2 }, (_, index) => allowedPost(`ごぼう ${index}`)) },
        master: TEST_MASTER,
        now,
      }),
    ).toEqual({ savedCount: MAX_GENERATED_GUT_POSTS });
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts: allowedPost("ごぼう") }, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    expect(await submitGutPosts({ firestore, uid: "bob", data: null, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
  });

  it(`1 人 1 日 (日本時間) に保存するのは ${DAILY_SUBMITTED_GUT_POST_LIMIT} 件まで。上限を超える分は保存せず、次の日 (日本時間の 0 時の後) はまた保存する`, async () => {
    await publishGut({ firestore, uid: "bob", now });
    let savedCount = 0;
    for (let index = 0; savedCount < DAILY_SUBMITTED_GUT_POST_LIMIT - 3; index++) {
      savedCount += (
        await submitGutPosts({
          firestore,
          uid: "bob",
          data: { posts: Array.from({ length: MAX_GENERATED_GUT_POSTS }, (_, postIndex) => allowedPost(`ごぼう ${index}-${postIndex}`)).slice(0, DAILY_SUBMITTED_GUT_POST_LIMIT - 3 - savedCount) },
          master: TEST_MASTER,
          now,
        })
      ).savedCount;
    }
    const fivePosts = { posts: Array.from({ length: 5 }, (_, index) => allowedPost(`納豆 ${index}`)) };
    expect(await submitGutPosts({ firestore, uid: "bob", data: fivePosts, master: TEST_MASTER, now })).toEqual({ savedCount: 3 });
    expect(await submitGutPosts({ firestore, uid: "bob", data: fivePosts, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    expect((await firestore.doc("users/bob").get()).get("dailySubmittedGutPosts")).toEqual({ date: "2026-12-05", count: DAILY_SUBMITTED_GUT_POST_LIMIT });
    // 公開し直しても、その日の数は 0 に戻らない
    await unpublishGut({ firestore, uid: "bob" });
    await publishGut({ firestore, uid: "bob", now });
    expect(await submitGutPosts({ firestore, uid: "bob", data: fivePosts, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    // 2026-12-05T15:00:00Z は日本時間の 2026-12-06 の 0 時
    expect(await submitGutPosts({ firestore, uid: "bob", data: fivePosts, master: TEST_MASTER, now: new Date("2026-12-05T15:00:00Z") })).toEqual({ savedCount: 5 });
    expect((await firestore.doc("users/bob").get()).get("dailySubmittedGutPosts")).toEqual({ date: "2026-12-06", count: 5 });
  });

  it("users/{uid} が無ければ id と createdDateTime を入れて作り、ある時は createdDateTime とほかのフィールドを残す", async () => {
    await publishGut({ firestore, uid: "bob", now });
    await firestore.doc("users/bob").delete();
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("ごぼう 1")] }, master: TEST_MASTER, now })).toEqual({ savedCount: 1 });
    expect((await firestore.doc("users/bob").get()).data()).toEqual({
      id: "bob",
      createdDateTime: Timestamp.fromDate(now),
      dailySubmittedGutPosts: { date: "2026-12-05", count: 1 },
    });
    await firestore.doc("users/bob").set({ createdDateTime: Timestamp.fromDate(new Date("2026-12-01T00:00:00Z")), otherField: "残す" }, { merge: true });
    expect(
      await submitGutPosts({
        firestore,
        uid: "bob",
        data: { posts: [allowedPost("ごぼう 2")] },
        master: TEST_MASTER,
        now: new Date(now.getTime() + 60 * 1000),
      }),
    ).toEqual({ savedCount: 1 });
    expect((await firestore.doc("users/bob").get()).data()).toEqual({
      id: "bob",
      createdDateTime: Timestamp.fromDate(new Date("2026-12-01T00:00:00Z")),
      otherField: "残す",
      dailySubmittedGutPosts: { date: "2026-12-05", count: 2 },
    });
  });

  it("0 時の前に受けた依頼が、次の日の回数を書いた後に届いた時は保存せず、次の日の回数を残す", async () => {
    await publishGut({ firestore, uid: "bob", now });
    // 2026-12-05T15:00:00Z: 日本時間の次の日 (2026-12-06) の 0 時
    expect(
      await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("次の日")] }, master: TEST_MASTER, now: new Date("2026-12-05T15:00:00Z") }),
    ).toEqual({ savedCount: 1 });
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts: [allowedPost("前の日")] }, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });
    expect((await firestore.doc("users/bob").get()).get("dailySubmittedGutPosts")).toEqual({ date: "2026-12-06", count: 1 });
    expect((await firestore.collection("publicGuts/bob/posts").get()).docs.map((document) => document.get("text"))).toEqual(["次の日"]);
  });

  it(`保存した後、新しい順で ${FOLLOWING_POSTS_PER_GUT} 件より古い公開の投稿を消す`, async () => {
    await publishGut({ firestore, uid: "bob", now });
    for (let index = 0; index < 5; index++) {
      await submitGutPosts({
        firestore,
        uid: "bob",
        data: { posts: Array.from({ length: MAX_GENERATED_GUT_POSTS }, (_, postIndex) => allowedPost(`ごぼう ${index}-${postIndex}`)) },
        master: TEST_MASTER,
        // 回ごとに 1 時間ずつ後にし、回の間で日時を重ねない
        now: new Date(now.getTime() + index * 60 * 60 * 1000),
      });
    }
    const texts = await publicPostTexts("bob");
    expect(texts).toHaveLength(FOLLOWING_POSTS_PER_GUT);
    expect(texts[0]).toBe("ごぼう 4-0");
    // 5 回 × 8 件 = 40 件のうち、古い 10 件 (1 回目の 8 件と 2 回目の後ろの 2 件) が消える
    expect(texts.at(-1)).toBe("ごぼう 1-5");
  });
});

describe("うんちの知らせ", () => {
  it("公開中の人のうんちで StoolNotice が 1 件足され、形を送らない時は形が null で、ほかの項目は入らず、期限が寿命の定数のとおり", async () => {
    await publishGut({ firestore, uid: "alice", now });
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 4, bristolScale: 6 }, now, maxDepartedCount: 100 });
    const notices = (await firestore.collection("publicGuts/alice/stoolNotices").get()).docs.map((document) => document.data());
    expect(notices).toHaveLength(1);
    expect(Object.keys(notices[0]).sort()).toEqual(["departedCount", "expireDateTime", "followCode", "form", "id", "noticedDateTime", "publicationID"]);
    expect(notices[0].form).toBeNull();
    expect(notices[0].followCode).toBe((await firestore.doc("publicGuts/alice").get()).get("followCode"));
    expect(notices[0].departedCount).toBe(4);
    expect((notices[0].expireDateTime as Timestamp).toMillis() - now.getTime()).toBe(STOOL_NOTICE_LIFETIME_MS);
    expect(STOOL_NOTICE_LIFETIME_MS).toBe(24 * 60 * 60 * 1000);
  });

  it("公開していない人のうんちでは足されない", async () => {
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 4 }, now, maxDepartedCount: 100 });
    expect(await documentIDs("publicGuts/bob/stoolNotices")).toEqual([]);
  });

  it("範囲の外の数は invalid-argument", async () => {
    await publishGut({ firestore, uid: "alice", now });
    for (const departedCount of [-1, 101, 1.5, "3"]) {
      await expect(noticeStool({ firestore, uid: "alice", data: { departedCount }, now, maxDepartedCount: 100 })).rejects.toMatchObject({
        code: "invalid-argument",
      });
    }
  });

  it("形を送ると知らせに形が入り、5 つの形のどれでも受け付ける (issue #154)", async () => {
    await publishGut({ firestore, uid: "alice", now });
    for (const form of ["pellets", "hard", "banana", "soft", "watery"]) {
      await firestore.doc("users/alice").set({ dailyStoolNotices: { date: "2026-12-05", count: 0 } }, { merge: true });
      await noticeStool({ firestore, uid: "alice", data: { departedCount: 1, form }, now, maxDepartedCount: 100 });
    }
    expect((await firestore.collection("publicGuts/alice/stoolNotices").get()).docs.map((document) => document.get("form")).sort()).toEqual(
      ["banana", "hard", "pellets", "soft", "watery"],
    );
  });

  it("5 つの形に無い形は invalid-argument で、知らせを足さない (issue #154)", async () => {
    await publishGut({ firestore, uid: "alice", now });
    for (const form of ["Banana", "mushy", 3, ""]) {
      await expect(noticeStool({ firestore, uid: "alice", data: { departedCount: 1, form }, now, maxDepartedCount: 100 })).rejects.toMatchObject({
        code: "invalid-argument",
      });
    }
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toEqual([]);
  });

  it("1 人 1 日の上限までは足し、上限を超えた知らせは断らずに足さない。次の日 (日本時間) はまた足す (issue #154)", async () => {
    await publishGut({ firestore, uid: "alice", now });
    for (let index = 0; index < DAILY_STOOL_NOTICE_LIMIT + 1; index++) {
      await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    }
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toHaveLength(DAILY_STOOL_NOTICE_LIMIT);
    expect(DAILY_STOOL_NOTICE_LIMIT).toBe(5);
    // 2026-12-05T15:00:00Z は日本時間の 12 月 6 日 0 時
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now: new Date("2026-12-05T15:00:00Z"), maxDepartedCount: 100 });
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toHaveLength(DAILY_STOOL_NOTICE_LIMIT + 1);
  });

  it("0 時の前に送った知らせが、次の日の回数を書いた後に届いた時は足さず、次の日の回数を残す (issue #154)", async () => {
    await publishGut({ firestore, uid: "alice", now });
    // 2026-12-05T15:00:00Z は日本時間の 12 月 6 日 0 時
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now: new Date("2026-12-05T15:00:00Z"), maxDepartedCount: 100 });
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 2 }, now, maxDepartedCount: 100 });
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toHaveLength(1);
    expect((await firestore.doc("users/alice").get()).get("dailyStoolNotices")).toEqual({ date: "2026-12-06", count: 1 });
  });

  it("データを全部消して公開し直しても、その日の知らせの数は戻らない (issue #154)", async () => {
    await publishGut({ firestore, uid: "alice", now });
    for (let index = 0; index < DAILY_STOOL_NOTICE_LIMIT; index++) {
      await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    }
    await deleteMyData({ firestore, uid: "alice", now });
    await publishGut({ firestore, uid: "alice", now });
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toEqual([]);
  });
});

describe("公開・フォロー・ブロック・削除", () => {
  /** bob が公開して投稿と知らせを持ち、alice が bob をフォローした状態を作り、bob のフォローの ID を返す */
  async function seedFollowing(): Promise<string> {
    const { followCode } = await publishGut({ firestore, uid: "bob", now });
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [
        { id: "p-old", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "古い", postedDateTime: "2026-12-05T10:00:00.000Z" },
        { id: "p-new", authorName: "酪酸菌", authorHandle: "butyr", authorBacteriumID: "b", text: "新しい", postedDateTime: "2026-12-05T11:00:00.000Z" },
      ],
      generationStartedDateTime: now,
    });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 2 }, now, maxDepartedCount: 100 });
    await followGut({ firestore, uid: "alice", data: { followCode: followCode!.toLowerCase() }, now });
    return followCode!;
  }

  it("公開は冪等で、2 回目は同じフォローの ID を返す", async () => {
    const first = await publishGut({ firestore, uid: "bob", now });
    expect(first.followCode).toMatch(/^[A-HJKMNP-Z2-9]{8}$/);
    expect(await publishGut({ firestore, uid: "bob", now })).toEqual(first);
  });

  it("ID でフォローすると、フォロー中の投稿が新しい順に並び、知らせは投稿と別に返る。名前 (uid) は答えに入らない", async () => {
    const followCode = await seedFollowing();
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.followCodes).toEqual([followCode]);
    expect(feed.posts.map((post) => post.text)).toEqual(["新しい", "古い"]);
    expect(feed.stoolNotices.map((notice) => notice.departedCount)).toEqual([2]);
    expect(JSON.stringify(feed)).not.toContain("bob");
  });

  it("投稿に含めてはいけない語を含む保存済みの投稿 (語を足す前に保存した「n 匹」の投稿) は返さず、似ているが含まない投稿は返す", async () => {
    await seedFollowing();
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [
        { id: "p-count", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "うんちで 12 匹が旅立ち", postedDateTime: "2026-12-05T12:00:00.000Z" },
        { id: "p-hiki", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "引き続き 発酵", postedDateTime: "2026-12-05T12:30:00.000Z" },
      ],
      generationStartedDateTime: now,
    });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).posts.map((post) => post.text)).toEqual(["引き続き 発酵", "新しい", "古い"]);
  });

  it("食材の名前の中の禁止する語 (とうがんの「がん」) は数えずに返し、病名の「がん」を書いた投稿は返さない (issue #127)", async () => {
    await seedFollowing();
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [
        { id: "p-wax-gourd", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "とうがん きた", postedDateTime: "2026-12-05T12:00:00.000Z" },
        { id: "p-cancer", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "とうがんで がん予防", postedDateTime: "2026-12-05T12:30:00.000Z" },
      ],
      generationStartedDateTime: now,
    });
    expect(
      (
        await fetchFollowingFeed({
          firestore,
          uid: "alice",
          foods: [...TEST_MASTER.foods, { id: "food:test:wax-gourd", name: "とうがん 果実 生", isCommon: false }],
          now,
        })
      ).posts.map((post) => post.text),
    ).toEqual(["とうがん きた", "新しい", "古い"]);
  });

  it("期限を過ぎた知らせは返さない", async () => {
    await seedFollowing();
    expect(
      (await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now: new Date(now.getTime() + STOOL_NOTICE_LIFETIME_MS + 1) })).stoolNotices,
    ).toEqual([]);
  });

  it("自分の腸はフォローできない。無い ID は not-found", async () => {
    const { followCode } = await publishGut({ firestore, uid: "bob", now });
    await expect(followGut({ firestore, uid: "bob", data: { followCode }, now })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(followGut({ firestore, uid: "alice", data: { followCode: "ZZZZZZZZ" }, now })).rejects.toMatchObject({ code: "not-found" });
  });

  it("相手が公開をやめた後でも、フォローした時の ID でフォローをやめられ、相手が公開し直しても出ない", async () => {
    const followCode = await seedFollowing();
    await unpublishGut({ firestore, uid: "bob" });
    await unfollowGut({ firestore, uid: "alice", data: { followCode } });
    expect(await documentIDs("users/alice/following")).toEqual([]);
    await publishGut({ firestore, uid: "bob", now });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual([]);
  });

  it("相手が公開し直すと前のフォロワーには出ず、新しい ID でフォローし直すと出て、その ID でフォローをやめられる", async () => {
    await seedFollowing();
    await unpublishGut({ firestore, uid: "bob" });
    const { followCode: newFollowCode } = await publishGut({ firestore, uid: "bob", now });
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
    await followGut({ firestore, uid: "alice", data: { followCode: newFollowCode }, now });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual([newFollowCode]);
    await unpublishGut({ firestore, uid: "bob" });
    await unfollowGut({ firestore, uid: "alice", data: { followCode: newFollowCode } });
    expect(await documentIDs("users/alice/following")).toEqual([]);
  });

  it("保存した時の公開がフォローした公開と違う投稿と知らせは、フォローの ID が同じでも出さない (親を読んだ後に公開し直して書かれたもの)", async () => {
    const followCode = await seedFollowing();
    // 公開し直して前と同じ ID を選び直した後の世代として書かれた投稿と知らせ (親の PublicGut はまだ前の公開のまま読まれた時の状態)
    await firestore.doc("publicGuts/bob/posts/p-republished").set({
      id: "p-republished",
      followCode,
      publicationID: "republished-publication",
      authorName: "乳酸菌",
      authorBacteriumID: "b",
      text: "公開し直した後",
      postedDateTime: Timestamp.fromDate(now),
    });
    await firestore.doc("publicGuts/bob/stoolNotices/n-republished").set({
      id: "n-republished",
      followCode,
      publicationID: "republished-publication",
      departedCount: 9,
      noticedDateTime: Timestamp.fromDate(now),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + STOOL_NOTICE_LIFETIME_MS)),
    });
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.followCodes).toEqual([followCode]);
    expect(feed.posts.map((post) => post.text)).toEqual(["新しい", "古い"]);
    expect(feed.stoolNotices.map((notice) => notice.departedCount)).toEqual([2]);
  });

  it("公開中なら、空いている ID に変えられ、自分の公開の状態とフォロー中の答えが新しい ID になる。同じ ID に変えるのは冪等", async () => {
    await seedFollowing();
    expect(await changeFollowCode({ firestore, uid: "bob", data: { followCode: "bobgut" } })).toEqual({ followCode: "BOBGUT" });
    expect(await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } })).toEqual({ followCode: "BOBGUT" });
    expect(await fetchMyPublicGut({ firestore, uid: "bob" })).toEqual({ followCode: "BOBGUT" });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual(["BOBGUT"]);
  });

  it("ほかの人の今の ID と、ほかの人が同じ公開の間に前に使っていた ID は選べない (already-exists)。自分の前の ID には戻せる", async () => {
    const bobFirstFollowCode = await seedFollowing();
    await publishGut({ firestore, uid: "carol", now });
    await changeFollowCode({ firestore, uid: "carol", data: { followCode: "CAROL" } });
    await expect(changeFollowCode({ firestore, uid: "bob", data: { followCode: "carol" } })).rejects.toMatchObject({ code: "already-exists" });
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    await expect(changeFollowCode({ firestore, uid: "carol", data: { followCode: bobFirstFollowCode } })).rejects.toMatchObject({ code: "already-exists" });
    expect(await changeFollowCode({ firestore, uid: "bob", data: { followCode: bobFirstFollowCode } })).toEqual({ followCode: bobFirstFollowCode });
    expect(await fetchMyPublicGut({ firestore, uid: "carol" })).toEqual({ followCode: "CAROL" });
  });

  it("同じ ID を 2 人が同時に選ぶと、片方だけが得る", async () => {
    await publishGut({ firestore, uid: "bob", now });
    await publishGut({ firestore, uid: "carol", now });
    const results = await Promise.allSettled(["bob", "carol"].map((uid) => changeFollowCode({ firestore, uid, data: { followCode: "SAMEID" } })));
    expect(results.filter((result) => result.status === "fulfilled")).toHaveLength(1);
    expect(results.filter((result) => result.status === "rejected").map((result) => (result as PromiseRejectedResult).reason)).toEqual([
      expect.objectContaining({ code: "already-exists" }),
    ]);
    expect((await firestore.collection("publicGuts").where("followCode", "==", "SAMEID").get()).size).toBe(1);
  });

  it("公開していなければ failed-precondition、ID の形でなければ invalid-argument", async () => {
    await expect(changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } })).rejects.toMatchObject({ code: "failed-precondition" });
    await publishGut({ firestore, uid: "bob", now });
    await expect(changeFollowCode({ firestore, uid: "bob", data: { followCode: "AB-CD" } })).rejects.toMatchObject({ code: "invalid-argument" });
  });

  it(`1 回の公開で持てる ID は ${MAX_FOLLOW_CODES_PER_PUBLICATION} 個までで、超えると resource-exhausted。今までの ID に戻すのは数えない。公開し直すと数え直す`, async () => {
    await publishGut({ firestore, uid: "bob", now });
    // 乱数の最初の ID と合わせて上限ちょうどになるまで選ぶ
    for (let index = 1; index < MAX_FOLLOW_CODES_PER_PUBLICATION; index++) {
      await changeFollowCode({ firestore, uid: "bob", data: { followCode: `BOB${index}X` } });
    }
    await expect(changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBOVER" } })).rejects.toMatchObject({ code: "resource-exhausted" });
    expect(await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOB1X" } })).toEqual({ followCode: "BOB1X" });
    await unpublishGut({ firestore, uid: "bob" });
    await publishGut({ firestore, uid: "bob", now });
    expect(await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBOVER" } })).toEqual({ followCode: "BOBOVER" });
  });

  it("ID を変えた後も、前の ID でフォローした人のフォロー中に出続け、前の ID で保存した投稿と知らせも出る。前の ID でもフォロー・フォローをやめる・ブロック・通報ができる", async () => {
    const previousFollowCode = await seedFollowing();
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.followCodes).toEqual(["BOBGUT"]);
    expect(feed.posts.map((post) => [post.text, post.followCode])).toEqual([
      ["新しい", "BOBGUT"],
      ["古い", "BOBGUT"],
    ]);
    expect(feed.stoolNotices.map((notice) => notice.departedCount)).toEqual([2]);

    // 前の ID (前の招待のリンク) でフォローすると、今の ID でフォローした状態になる
    await followGut({ firestore, uid: "dave", data: { followCode: previousFollowCode }, now });
    expect((await firestore.doc("users/dave/following/bob").get()).get("followCode")).toBe("BOBGUT");
    await reportGut({ firestore, uid: "dave", data: { followCode: previousFollowCode, postID: null }, now });
    expect((await firestore.collection("reports").get()).docs.map((document) => document.get("reportedUID"))).toEqual(["bob"]);
    await unfollowGut({ firestore, uid: "alice", data: { followCode: previousFollowCode } });
    expect(await documentIDs("users/alice/following")).toEqual([]);
    await blockGut({ firestore, uid: "dave", data: { followCode: previousFollowCode }, now });
    expect(await documentIDs("users/dave/blocks")).toEqual(["bob"]);
  });

  it("ID を選べるようにする前に公開した文書 (followCodes と publicationID が無い) も、今の ID でフォロー中に出て、その時に書いた投稿も出て、ID を変えられる", async () => {
    await firestore.doc("publicGuts/bob").set({ id: "bob", followCode: "ABCDEFGH", publishedDateTime: Timestamp.fromDate(now) });
    // publicationID を足す前に書いたフォローと投稿 (publicationID を持たない)
    await firestore.doc("users/alice/following/bob").set({ id: "bob", followCode: "ABCDEFGH", followedDateTime: Timestamp.fromDate(now) });
    await firestore.doc("publicGuts/bob/posts/p-legacy").set({
      id: "p-legacy",
      followCode: "ABCDEFGH",
      authorName: "乳酸菌",
      authorBacteriumID: "b",
      text: "前から",
      postedDateTime: Timestamp.fromDate(now),
    });
    // 親を読んだ後に公開し直して同じ ID を選んだ時に、新しい公開として書かれた投稿は出ない
    await firestore.doc("publicGuts/bob/posts/p-next-publication").set({
      id: "p-next-publication",
      followCode: "ABCDEFGH",
      publicationID: "next-publication",
      authorName: "乳酸菌",
      authorBacteriumID: "b",
      text: "次の公開",
      postedDateTime: Timestamp.fromDate(now),
    });
    // 親を読んだ後に公開し直して同じ ID を選んだ時に、新しい公開として書かれた知らせとフォローも出ない
    await firestore.doc("publicGuts/bob/stoolNotices/n-next-publication").set({
      id: "n-next-publication",
      followCode: "ABCDEFGH",
      publicationID: "next-publication",
      departedCount: 3,
      noticedDateTime: Timestamp.fromDate(now),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + 24 * 60 * 60 * 1000)),
    });
    await firestore.doc("users/dave/following/bob").set({ id: "bob", followCode: "ABCDEFGH", publicationID: "next-publication", followedDateTime: Timestamp.fromDate(now) });
    expect((await fetchFollowingFeed({ firestore, uid: "dave", foods: TEST_MASTER.foods, now })).followCodes).toEqual([]);
    // 公開した後に保存した、公開した日時より前の時刻の投稿 (AI が作るその日のタイムラインの朝の投稿) も出る
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [{ id: "p-morning", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "朝", postedDateTime: new Date(now.getTime() - 60 * 60 * 1000).toISOString() }],
      generationStartedDateTime: now,
    });
    // 前の公開をやめた時に消し残った、同じ ID で今の公開より前に書かれた知らせは出ない
    await firestore.doc("publicGuts/bob/stoolNotices/n-leftover").set({
      id: "n-leftover",
      followCode: "ABCDEFGH",
      departedCount: 4,
      noticedDateTime: Timestamp.fromDate(new Date(now.getTime() - 60 * 60 * 1000)),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + 24 * 60 * 60 * 1000)),
    });
    // 前の公開の ID で書かれた投稿 (親を読んだ後に公開し直した時に残りうるもの) は出ない
    await firestore.doc("publicGuts/bob/posts/p-previous").set({
      id: "p-previous",
      followCode: "ZYXWVUTS",
      authorName: "乳酸菌",
      authorBacteriumID: "b",
      text: "前の公開",
      postedDateTime: Timestamp.fromDate(now),
    });
    const legacyFeed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(legacyFeed.posts.map((post) => post.text)).toEqual(["前から", "朝"]);
    expect(legacyFeed.stoolNotices).toEqual([]);
    await followGut({ firestore, uid: "carol", data: { followCode: "ABCDEFGH" }, now });
    expect((await fetchFollowingFeed({ firestore, uid: "carol", foods: TEST_MASTER.foods, now })).followCodes).toEqual(["ABCDEFGH"]);
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    expect((await firestore.doc("publicGuts/bob").get()).get("followCodes")).toEqual(["ABCDEFGH", "BOBGUT"]);
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual(["BOBGUT"]);
  });

  it("ID を変えた後に公開し直すと、前の公開の ID でフォローした人には出ず、前の公開の ID はほかの人が選べる", async () => {
    await seedFollowing();
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    await unpublishGut({ firestore, uid: "bob" });
    await publishGut({ firestore, uid: "bob", now });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual([]);
    await publishGut({ firestore, uid: "carol", now });
    expect(await changeFollowCode({ firestore, uid: "carol", data: { followCode: "BOBGUT" } })).toEqual({ followCode: "BOBGUT" });
  });

  it("公開し直した人が前の公開の ID を選び直しても、前の公開のフォロワーには出ない。その ID でフォローし直すと出る", async () => {
    await seedFollowing();
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    await unpublishGut({ firestore, uid: "bob" });
    await publishGut({ firestore, uid: "bob", now });
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 5 }, now, maxDepartedCount: 100 });
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
    await followGut({ firestore, uid: "alice", data: { followCode: "BOBGUT" }, now });
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.followCodes).toEqual(["BOBGUT"]);
    expect(feed.stoolNotices.map((notice) => notice.departedCount)).toEqual([5]);
  });

  it("publicationID を足す前の公開で、公開し直した後に前の公開の ID を選び直しても、前の公開のフォロワーには出ない。その ID でフォローし直すと出る", async () => {
    // 前の公開 (ABCDEFGH) の時に alice がフォローし、bob は公開し直して BCDEFGHJ になっていた (どちらも publicationID を足す前)
    await firestore.doc("users/alice/following/bob").set({ id: "bob", followCode: "ABCDEFGH", followedDateTime: Timestamp.fromDate(new Date(now.getTime() - 60 * 60 * 1000)) });
    await firestore.doc("publicGuts/bob").set({ id: "bob", followCode: "BCDEFGHJ", publishedDateTime: Timestamp.fromDate(now) });
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "ABCDEFGH" } });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 5 }, now, maxDepartedCount: 100 });
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
    await followGut({ firestore, uid: "alice", data: { followCode: "ABCDEFGH" }, now });
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.followCodes).toEqual(["ABCDEFGH"]);
    expect(feed.stoolNotices.map((notice) => notice.departedCount)).toEqual([5]);
  });

  it("フォロー済みでもう一度フォローしても日時は変わらず、相手が ID を変えた後にフォローし直すと今の ID になる", async () => {
    await seedFollowing();
    const followedDateTime = (await firestore.doc("users/alice/following/bob").get()).get("followedDateTime") as Timestamp;
    const { followCode } = await publishGut({ firestore, uid: "bob", now });
    await followGut({ firestore, uid: "alice", data: { followCode }, now: new Date(now.getTime() + 60 * 1000) });
    expect(((await firestore.doc("users/alice/following/bob").get()).get("followedDateTime") as Timestamp).isEqual(followedDateTime)).toBe(true);
    await changeFollowCode({ firestore, uid: "bob", data: { followCode: "BOBGUT" } });
    await followGut({ firestore, uid: "alice", data: { followCode: "BOBGUT" }, now: new Date(now.getTime() + 60 * 1000) });
    expect((await firestore.doc("users/alice/following/bob").get()).get("followCode")).toBe("BOBGUT");
  });

  it("フォローの文書に、フォローした時の ID と公開の ID が入る", async () => {
    const followCode = await seedFollowing();
    const publicationID = (await firestore.doc("publicGuts/bob").get()).get("publicationID");
    expect(publicationID).toEqual(expect.any(String));
    expect((await firestore.doc("users/alice/following/bob").get()).data()).toMatchObject({ id: "bob", followCode, publicationID });
    expect((await firestore.doc("publicGuts/bob/posts/p-new").get()).get("publicationID")).toBe(publicationID);
  });

  it("フォローをやめると、フォロー中に出なくなる", async () => {
    const followCode = await seedFollowing();
    await unfollowGut({ firestore, uid: "alice", data: { followCode } });
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
  });

  it("ブロックした人の投稿と知らせが出ず、フォローも外れる", async () => {
    const followCode = await seedFollowing();
    await blockGut({ firestore, uid: "alice", data: { followCode }, now });
    expect(await documentIDs("users/alice/blocks")).toEqual(["bob"]);
    expect(await documentIDs("users/alice/following")).toEqual([]);
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
  });

  it("ブロックした人はフォローし直せず、投稿と知らせも出ない", async () => {
    const followCode = await seedFollowing();
    await blockGut({ firestore, uid: "alice", data: { followCode }, now });
    await expect(followGut({ firestore, uid: "alice", data: { followCode }, now })).rejects.toMatchObject({ code: "invalid-argument" });
    expect(await documentIDs("users/alice/following")).toEqual([]);
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
  });

  it("投稿を通報すると Report が 1 件足される。無い投稿は not-found", async () => {
    const followCode = await seedFollowing();
    await reportGut({ firestore, uid: "alice", data: { followCode, postID: "p-new" }, now });
    const reports = (await firestore.collection("reports").get()).docs.map((document) => document.data());
    expect(reports).toHaveLength(1);
    expect(reports[0]).toMatchObject({ reporterUID: "alice", reportedUID: "bob", reportedPostID: "p-new", reportedPostText: "新しい" });
    await expect(reportGut({ firestore, uid: "alice", data: { followCode, postID: "p-none" }, now })).rejects.toMatchObject({
      code: "not-found",
    });
  });

  it("公開をやめた後に届いた投稿と知らせは保存しない", async () => {
    await seedFollowing();
    await unpublishGut({ firestore, uid: "bob" });
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [{ id: "late", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "遅れて届いた", postedDateTime: now.toISOString() }],
      generationStartedDateTime: now,
    });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect(await documentIDs("publicGuts/bob/stoolNotices")).toEqual([]);
  });

  it("投稿の保存と公開をやめる操作が同時に走っても、公開をやめた後に投稿と知らせが残らない", async () => {
    await seedFollowing();
    await Promise.all([
      savePublishedGutPosts({
        firestore,
        uid: "bob",
        posts: [{ id: "race", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "同時", postedDateTime: now.toISOString() }],
        generationStartedDateTime: now,
      }),
      noticeStool({ firestore, uid: "bob", data: { departedCount: 1 }, now, maxDepartedCount: 100 }),
      unpublishGut({ firestore, uid: "bob" }),
    ]);
    expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect(await documentIDs("publicGuts/bob/stoolNotices")).toEqual([]);
  });

  /**
   * 公開をやめる処理 (unpublishGut) の途中の決まった時点で、別の処理 (interruption) を 1 回だけ走らせて unpublishGut を呼ぶ。
   * 渡す Firestore は unpublishGut が使う操作 (publicGuts/bob の削除・下のコレクションの読み込み・bulkWriter) だけを持ち、返り値は本物。
   * timing が afterParentDeleted なら親を消した直後 (下を読む前)、afterSubcollectionsRead なら下の 2 つのコレクションを両方読んだ後 (消す前) に走らせる。
   * deleteErrorCode を渡すと、bulkWriter の削除は文書を本当に消した後に、その番号のエラーで失敗する (サーバーが返す番号を決めて確かめるため)
   */
  async function unpublishGutInterrupted({
    timing,
    interruption,
    deleteErrorCode,
  }: {
    timing: "afterParentDeleted" | "afterSubcollectionsRead";
    interruption: () => Promise<void>;
    deleteErrorCode?: number;
  }): Promise<void> {
    const publicGutReference = firestore.collection("publicGuts").doc("bob");
    let interrupting: Promise<void> | undefined;
    // 下の 2 つのコレクション (posts・stoolNotices) を両方読み終えた時に解決する。片方を読んだだけで割り込むと、もう片方は割り込みの後の状態を読むため
    let readCollectionCount = 0;
    let resolveBothRead: () => void = () => {};
    const bothRead = new Promise<void>((resolve) => {
      resolveBothRead = resolve;
    });
    await unpublishGut({
      firestore: {
        bulkWriter: () => {
          const bulkWriter = firestore.bulkWriter();
          if (deleteErrorCode === undefined) {
            return bulkWriter;
          }
          return {
            delete: async (documentReference: DocumentReference) => {
              await documentReference.delete();
              throw Object.assign(new Error(`削除の失敗 (番号 ${deleteErrorCode})`), { code: deleteErrorCode });
            },
            close: () => bulkWriter.close(),
          };
        },
        collection: () => ({
          doc: () => ({
            delete: async () => {
              const writeResult = await publicGutReference.delete();
              if (timing === "afterParentDeleted") {
                await (interrupting ??= interruption());
              }
              return writeResult;
            },
            collection: (collectionName: string) => ({
              get: async () => {
                const snapshot = await publicGutReference.collection(collectionName).get();
                if (timing === "afterSubcollectionsRead") {
                  readCollectionCount += 1;
                  if (readCollectionCount === 2) {
                    resolveBothRead();
                  }
                  await bothRead;
                  await (interrupting ??= interruption());
                }
                return snapshot;
              },
            }),
          }),
        }),
      } as unknown as Firestore,
      uid: "bob",
    });
  }

  /** 公開し直して、投稿 p-old を書き直し、投稿 p-after を書き足し、知らせ (旅立った菌 3 匹) を保存する。公開し直した時のフォローの ID を返す */
  async function republishAndWrite(): Promise<string> {
    const { followCode } = await publishGut({ firestore, uid: "bob", now });
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [
        { id: "p-old", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "書き直した", postedDateTime: now.toISOString() },
        { id: "p-after", authorName: "酪酸菌", authorHandle: "butyr", authorBacteriumID: "b", text: "後から", postedDateTime: now.toISOString() },
      ],
      generationStartedDateTime: now,
    });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 3 }, now, maxDepartedCount: 100 });
    return followCode!;
  }

  // 親を消した直後: 公開し直して書いた文書は、親を消した時刻より後に書かれたため、読んでも消さない (時刻で絞る守り)。
  // 下を読んだ後: 読んだ時の p-old は親を消す前の文書だが、消す前に書き直されたため消さない (lastUpdateTime の前提条件の守り)
  for (const timing of ["afterParentDeleted", "afterSubcollectionsRead"] as const) {
    it(`公開をやめる処理の途中 (${timing}) に公開し直しても、作り直した PublicGut と、その後に書いた投稿と知らせは消えず、前の投稿と知らせは消える`, async () => {
      await seedFollowing();
      let republishedFollowCode: string | undefined;
      await unpublishGutInterrupted({
        timing,
        interruption: async () => {
          republishedFollowCode = await republishAndWrite();
        },
      });
      expect((await firestore.doc("publicGuts/bob").get()).get("followCode")).toBe(republishedFollowCode);
      expect(await documentIDs("publicGuts/bob/posts")).toEqual(["p-after", "p-old"]);
      expect((await firestore.doc("publicGuts/bob/posts/p-old").get()).get("text")).toBe("書き直した");
      expect((await firestore.collection("publicGuts/bob/stoolNotices").get()).docs.map((document) => document.get("departedCount"))).toEqual([3]);
    });
  }

  // 5 (NOT_FOUND)・9 (FAILED_PRECONDITION) は消えている・書き直されたとして成功にする。似ているが別の失敗 (7 PERMISSION_DENIED) は投げる
  for (const deleteErrorCode of [5, 9]) {
    it(`下の文書の削除が ${deleteErrorCode} で失敗しても、公開をやめる処理は成功する`, async () => {
      await seedFollowing();
      await expect(
        unpublishGutInterrupted({ timing: "afterSubcollectionsRead", interruption: async () => {}, deleteErrorCode }),
      ).resolves.toBeUndefined();
      expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
    });
  }

  it("下の文書の削除が 7 (PERMISSION_DENIED) で失敗した時は、公開をやめる処理も失敗する", async () => {
    await seedFollowing();
    await expect(
      unpublishGutInterrupted({ timing: "afterSubcollectionsRead", interruption: async () => {}, deleteErrorCode: 7 }),
    ).rejects.toMatchObject({ code: 7 });
  });

  it("公開をやめる処理の途中に、別の公開をやめる処理が下の文書を先に消しても、失敗せずにすべて消える", async () => {
    await seedFollowing();
    await unpublishGutInterrupted({
      timing: "afterSubcollectionsRead",
      interruption: () => unpublishGut({ firestore, uid: "bob" }),
    });
    expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect(await documentIDs("publicGuts/bob/stoolNotices")).toEqual([]);
  });

  it("投稿を作り始めた後に公開し直した腸には、その投稿を保存しない。作り始める前に公開し直していれば保存する", async () => {
    const post = { id: "p", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "やあ", postedDateTime: now.toISOString() };
    await publishGut({ firestore, uid: "bob", now });
    // 公開し直した日時 (now) の 1 ミリ秒前に作り始めた投稿: 公開をやめる前に作り始めた投稿
    await savePublishedGutPosts({ firestore, uid: "bob", posts: [post], generationStartedDateTime: new Date(now.getTime() - 1) });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    // 公開し直した日時と同じ日時に作り始めた投稿: 公開し直した後の記録から作った投稿
    await savePublishedGutPosts({ firestore, uid: "bob", posts: [post], generationStartedDateTime: now });
    expect(await documentIDs("publicGuts/bob/posts")).toEqual(["p"]);
  });

  it("公開をやめると、その人の PublicGut・PublicGutPost・StoolNotice が残らず、フォロー中にも出ない", async () => {
    await seedFollowing();
    await unpublishGut({ firestore, uid: "bob" });
    expect((await firestore.doc("publicGuts/bob").get()).exists).toBe(false);
    expect(await documentIDs("publicGuts/bob/posts")).toEqual([]);
    expect(await documentIDs("publicGuts/bob/stoolNotices")).toEqual([]);
    expect(await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).toEqual({ followCodes: [], posts: [], stoolNotices: [] });
  });

  it("自分のデータを全部消すと、User・Following・Block・PublicGut・PublicGutPost・StoolNotice が残らない", async () => {
    await seedFollowing();
    await reserveAICall({ firestore, uid: "bob", now });
    await publishGut({ firestore, uid: "alice", now });
    await savePublishedGutPosts({
      firestore,
      uid: "alice",
      posts: [{ id: "a1", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "やあ", postedDateTime: now.toISOString() }],
      generationStartedDateTime: now,
    });
    await noticeStool({ firestore, uid: "alice", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    await reserveAICall({ firestore, uid: "alice", now });
    const { followCode: bobFollowCode } = await publishGut({ firestore, uid: "bob", now });
    await blockGut({ firestore, uid: "alice", data: { followCode: bobFollowCode }, now });

    await deleteMyData({ firestore, uid: "alice", now });

    expect((await firestore.doc("users/alice").get()).exists).toBe(false);
    expect(await documentIDs("users/alice/following")).toEqual([]);
    expect(await documentIDs("users/alice/blocks")).toEqual([]);
    expect((await firestore.doc("publicGuts/alice").get()).exists).toBe(false);
    expect(await documentIDs("publicGuts/alice/posts")).toEqual([]);
    expect(await documentIDs("publicGuts/alice/stoolNotices")).toEqual([]);
    // ほかの人のデータは残る
    expect((await firestore.doc("users/bob").get()).exists).toBe(true);
    expect(await documentIDs("publicGuts/bob/posts")).toEqual(["p-new", "p-old"]);
  });
});

describe("フォローできる人の数の上限 (issue #154)", () => {
  /** `uids` の人を公開し、フォローの ID を同じ順で返す */
  async function publishGuts(uids: string[]): Promise<string[]> {
    // 1 人ずつ公開する。同時に公開すると Firestore の Emulator が transaction を取り合わせて待たせ、
    // この describe のテストが 1 件 3 秒を超え、既定の 5 秒で落ちた (CI の run 50453966798。ほかの describe の公開は 1 件 50ms ほど)
    const followCodes: string[] = [];
    for (const uid of uids) {
      followCodes.push((await publishGut({ firestore, uid, now })).followCode);
    }
    return followCodes;
  }

  /** フォローされる人の uid。上限より 2 人多い */
  const followedUIDs = Array.from({ length: MAX_FOLLOWINGS + 2 }, (_, index) => `gut${index}`);

  it("今の公開に向けたフォローが上限に達すると次の人を断り、フォロー済みの人のフォローし直しは断らない", async () => {
    const followCodes = await publishGuts(followedUIDs);
    for (const followCode of followCodes.slice(0, MAX_FOLLOWINGS)) {
      await followGut({ firestore, uid: "alice", data: { followCode }, now });
    }
    await expect(followGut({ firestore, uid: "alice", data: { followCode: followCodes[MAX_FOLLOWINGS] }, now })).rejects.toMatchObject({
      code: "resource-exhausted",
    });
    await followGut({ firestore, uid: "alice", data: { followCode: followCodes[0] }, now });
    expect((await documentIDs("users/alice/following")).sort()).toEqual(followedUIDs.slice(0, MAX_FOLLOWINGS).sort());
  });

  it("公開をやめた人・公開し直した人へのフォローは数えず、上限に達していてもほかの人をフォローできる", async () => {
    const followCodes = await publishGuts(followedUIDs);
    for (const followCode of followCodes.slice(0, MAX_FOLLOWINGS)) {
      await followGut({ firestore, uid: "alice", data: { followCode }, now });
    }
    await unpublishGut({ firestore, uid: followedUIDs[0] });
    await followGut({ firestore, uid: "alice", data: { followCode: followCodes[MAX_FOLLOWINGS] }, now });
    await unpublishGut({ firestore, uid: followedUIDs[1] });
    await publishGut({ firestore, uid: followedUIDs[1], now });
    await followGut({ firestore, uid: "alice", data: { followCode: followCodes[MAX_FOLLOWINGS + 1] }, now });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes.sort()).toEqual(
      [...followCodes.slice(2, MAX_FOLLOWINGS + 2)].sort(),
    );
  });

  it("同時にフォローしても、上限より多くはフォローできない", async () => {
    // transaction が取り合いで失敗する呼び出しもあるため、成功した数ではなく上限を超えないことを確かめる
    // 上限より 1 人多い人を同時にフォローする
    await Promise.allSettled((await publishGuts(followedUIDs.slice(0, MAX_FOLLOWINGS + 1))).map((followCode) => followGut({ firestore, uid: "alice", data: { followCode }, now })));
    const followingCount = (await documentIDs("users/alice/following")).length;
    expect(followingCount).toBeGreaterThan(0);
    expect(followingCount).toBeLessThanOrEqual(MAX_FOLLOWINGS);
    // 60 秒: Firestore の Emulator は取り合った transaction を待たせてから再試行させ、既定の 5 秒を超えた (CI の run 50433107720)
  }, 60_000);

  it("上限を足す前に多くフォローしていた人のフォロー中は、フォローした日時の新しい上限の人数ぶんだけ読む", async () => {
    const followCodes = await publishGuts(followedUIDs);
    // 上限を足す前のフォローを再現するため、followGut を通さずに書く
    await Promise.all(
      followedUIDs.map(async (uid, index) =>
        firestore.doc(`users/alice/following/${uid}`).set({
          id: uid,
          followCode: followCodes[index],
          publicationID: (await firestore.doc(`publicGuts/${uid}`).get()).get("publicationID"),
          followedDateTime: Timestamp.fromDate(new Date(now.getTime() + index * 1000)),
        }),
      ),
    );
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).followCodes).toEqual(
      followCodes.slice(followedUIDs.length - MAX_FOLLOWINGS).reverse(),
    );
  });
});

describe("費用の歯止め (issue #154)", () => {
  /** `uid` が公開し、alice が `uid` をフォローした状態を作り、フォローの ID を返す */
  async function followPublished(uid: string): Promise<string> {
    const { followCode } = await publishGut({ firestore, uid, now });
    await followGut({ firestore, uid: "alice", data: { followCode }, now });
    return followCode!;
  }

  it("フォロー中の画面は、形のある知らせと無い知らせの両方を返す", async () => {
    await followPublished("bob");
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 2, form: "banana" }, now, maxDepartedCount: 100 });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 3 }, now: new Date(now.getTime() + 1000), maxDepartedCount: 100 });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).stoolNotices.map(({ departedCount, form }) => ({ departedCount, form }))).toEqual([
      { departedCount: 3, form: null },
      { departedCount: 2, form: "banana" },
    ]);
  });

  it("形を足す前に保存した知らせ (form の無い文書) は、形を null にして返す", async () => {
    await followPublished("bob");
    const publicGut = await firestore.doc("publicGuts/bob").get();
    await firestore.doc("publicGuts/bob/stoolNotices/n-before-form").set({
      id: "n-before-form",
      followCode: publicGut.get("followCode"),
      publicationID: publicGut.get("publicationID"),
      departedCount: 4,
      noticedDateTime: Timestamp.fromDate(now),
      expireDateTime: Timestamp.fromDate(new Date(now.getTime() + STOOL_NOTICE_LIFETIME_MS)),
    });
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).stoolNotices).toEqual([
      { id: "n-before-form", departedCount: 4, form: null, noticedDateTime: now.toISOString() },
    ]);
  });

  it("1 人のフォロー先から読む知らせは、新しい 5 件まで", async () => {
    await followPublished("bob");
    const publicGut = await firestore.doc("publicGuts/bob").get();
    // 上限を足す前に保存した知らせを再現するため、noticeStool を通さずに書く
    await Promise.all(
      Array.from({ length: FOLLOWING_STOOL_NOTICES_PER_GUT + 2 }, (_, index) =>
        firestore.doc(`publicGuts/bob/stoolNotices/n${index}`).set({
          id: `n${index}`,
          followCode: publicGut.get("followCode"),
          publicationID: publicGut.get("publicationID"),
          departedCount: index,
          form: null,
          noticedDateTime: Timestamp.fromDate(new Date(now.getTime() - index * 60_000)),
          expireDateTime: Timestamp.fromDate(new Date(now.getTime() - index * 60_000 + STOOL_NOTICE_LIFETIME_MS)),
        }),
      ),
    );
    expect(FOLLOWING_STOOL_NOTICES_PER_GUT).toBe(5);
    expect((await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now })).stoolNotices.map((notice) => notice.id)).toEqual([
      "n0",
      "n1",
      "n2",
      "n3",
      "n4",
    ]);
  });

  it("知らせだけを読む道は、フォロー中の画面と同じフォローの ID と知らせを返し、投稿を返さない", async () => {
    const followCode = await followPublished("bob");
    await savePublishedGutPosts({
      firestore,
      uid: "bob",
      posts: [{ id: "p1", authorName: "乳酸菌", authorHandle: "lacto", authorBacteriumID: "b", text: "ごぼう", postedDateTime: "2026-12-05T11:00:00.000Z" }],
      generationStartedDateTime: now,
    });
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 2, form: "soft" }, now, maxDepartedCount: 100 });
    const feed = await fetchFollowingFeed({ firestore, uid: "alice", foods: TEST_MASTER.foods, now });
    expect(feed.posts).toHaveLength(1);
    expect(await fetchFollowingStoolNotices({ firestore, uid: "alice", now, isInMaintenance: false })).toEqual({ followCodes: [followCode], stoolNotices: feed.stoolNotices });
  });

  it("知らせだけを読む道も、ブロックした人と公開をやめた人の知らせを返さない", async () => {
    const bobFollowCode = await followPublished("bob");
    await followPublished("carol");
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 1 }, now, maxDepartedCount: 100 });
    await noticeStool({ firestore, uid: "carol", data: { departedCount: 2 }, now, maxDepartedCount: 100 });
    await blockGut({ firestore, uid: "alice", data: { followCode: bobFollowCode }, now });
    await unpublishGut({ firestore, uid: "carol" });
    expect(await fetchFollowingStoolNotices({ firestore, uid: "alice", now, isInMaintenance: false })).toEqual({ followCodes: [], stoolNotices: [] });
  });

  it("メンテナンス中の知らせだけを読む道は、知らせを返さずフォローの ID だけを返す (フォローの解除の画面が一覧を読めるように)", async () => {
    const followCode = await followPublished("bob");
    await noticeStool({ firestore, uid: "bob", data: { departedCount: 2 }, now, maxDepartedCount: 100 });
    expect(await fetchFollowingStoolNotices({ firestore, uid: "alice", now, isInMaintenance: false })).toMatchObject({ followCodes: [followCode], stoolNotices: [{ departedCount: 2 }] });
    expect(await fetchFollowingStoolNotices({ firestore, uid: "alice", now, isInMaintenance: true })).toEqual({ followCodes: [followCode], stoolNotices: [] });
  });

  it("通報は 1 人 1 日 20 件まで。超えると resource-exhausted で、Report を足さない。次の日 (日本時間) はまた通報できる", async () => {
    const followCode = await followPublished("bob");
    for (let index = 0; index < DAILY_REPORT_LIMIT; index++) {
      await reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now });
    }
    await expect(reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now })).rejects.toMatchObject({ code: "resource-exhausted" });
    expect(await documentIDs("reports")).toHaveLength(DAILY_REPORT_LIMIT);
    expect(DAILY_REPORT_LIMIT).toBe(20);
    await reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now: new Date("2026-12-05T15:00:00Z") });
    expect(await documentIDs("reports")).toHaveLength(DAILY_REPORT_LIMIT + 1);
  });

  it("0 時の前に送った通報が、次の日の回数を書いた後に届いた時は resource-exhausted で断り、次の日の回数を残す", async () => {
    const followCode = await followPublished("bob");
    // 2026-12-05T15:00:00Z は日本時間の 12 月 6 日 0 時
    await reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now: new Date("2026-12-05T15:00:00Z") });
    await expect(reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now })).rejects.toMatchObject({ code: "resource-exhausted" });
    expect(await documentIDs("reports")).toHaveLength(1);
    expect((await firestore.doc("users/alice").get()).get("dailyReports")).toEqual({ date: "2026-12-06", count: 1 });
  });

  it("データを全部消しても、その日の通報の数は戻らない", async () => {
    const followCode = await followPublished("bob");
    for (let index = 0; index < DAILY_REPORT_LIMIT; index++) {
      await reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now });
    }
    await deleteMyData({ firestore, uid: "alice", now });
    await expect(reportGut({ firestore, uid: "alice", data: { followCode, postID: null }, now })).rejects.toMatchObject({ code: "resource-exhausted" });
  });

  it("データを全部消して公開し直しても、その日に受け取った投稿の数は戻らない。前の日の数は残さない", async () => {
    await publishGut({ firestore, uid: "bob", now });
    await firestore.doc("users/bob").set({ dailySubmittedGutPosts: { date: "2026-12-05", count: DAILY_SUBMITTED_GUT_POST_LIMIT } }, { merge: true });
    await deleteMyData({ firestore, uid: "bob", now });
    expect((await firestore.doc("aiDailyCounts/2026-12-05").get()).get(new FieldPath("deletedUserSubmittedGutPostCounts", "bob"))).toBe(
      DAILY_SUBMITTED_GUT_POST_LIMIT,
    );
    await publishGut({ firestore, uid: "bob", now });
    // 受け取りの上限の前に、検査 (keepAllowedGutPosts) を通る投稿であることを、別の人の受け取りで確かめる
    const posts = [{ authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido", authorBacteriumID: "bacterium:test:bifido", text: "ごぼう きた" }];
    await publishGut({ firestore, uid: "dave", now });
    expect(await submitGutPosts({ firestore, uid: "dave", data: { posts }, master: TEST_MASTER, now })).toEqual({ savedCount: 1 });
    expect(await submitGutPosts({ firestore, uid: "bob", data: { posts }, master: TEST_MASTER, now })).toEqual({ savedCount: 0 });

    await firestore.doc("users/carol").set({ id: "carol", dailySubmittedGutPosts: { date: "2026-12-04", count: 3 } });
    await deleteMyData({ firestore, uid: "carol", now });
    expect((await firestore.doc("aiDailyCounts/2026-12-04").get()).exists).toBe(false);
  });
});
