import { describe, expect, it, vi } from "vitest";

import { MAX_TEXT_INPUT_BYTES } from "../../src/ai_call_limit";
import {
  FORBIDDEN_GUT_POST_WORDS,
  GUT_POST_REQUEST_LIMITS,
  MAX_GENERATED_GUT_POSTS,
  generateGutPosts,
  gutPostClaudeRequest,
  keepAllowedGutPosts,
  parseGutPostRequest,
} from "../../src/gut_posts";
import { loadMaster } from "../../src/master";
import { createTestAICallDependencies } from "../support/ai_call_dependencies";
import { TEST_MASTER } from "../support/master";

const validRequest = { meals: [{ foodName: "ごぼう", grams: 50 }, { foodName: "納豆", grams: null }], walkMinutes: 30, stool: null };

/** 投稿 1 件の答え。引数で一部を差し替える */
function answerPost(overrides: Record<string, unknown> = {}) {
  return { authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido", authorBacteriumID: "bacterium:test:bifido", text: "ごぼう きた", ...overrides };
}

describe("parseGutPostRequest", () => {
  it("お通じの形と実感は、依頼に入っていても読まずに捨てる", () => {
    expect(
      parseGutPostRequest({
        data: { ...validRequest, stool: { departedCount: 3, bristolScale: 4 }, feeling: "good", bristolScale: 4 },
        master: TEST_MASTER,
      }),
    ).toEqual({ ...validRequest, stool: { departedCount: 3 } });
  });

  it("同梱の一覧に無い食材の名前は invalid-argument", () => {
    expect(() => parseGutPostRequest({ data: { ...validRequest, meals: [{ foodName: "ラーメン", grams: 1 }] }, master: TEST_MASTER })).toThrow(
      expect.objectContaining({ code: "invalid-argument" }),
    );
  });

  it("上限の外の値は invalid-argument、上限ちょうどは受け付ける", () => {
    for (const data of [
      { ...validRequest, walkMinutes: GUT_POST_REQUEST_LIMITS.walkMinutes + 1 },
      { ...validRequest, walkMinutes: -1 },
      { ...validRequest, meals: [{ foodName: "ごぼう", grams: GUT_POST_REQUEST_LIMITS.grams + 1 }] },
      { ...validRequest, meals: [{ foodName: "ごぼう", grams: 0 }] },
      { ...validRequest, meals: Array.from({ length: GUT_POST_REQUEST_LIMITS.meals + 1 }, () => ({ foodName: "ごぼう", grams: null })) },
      { ...validRequest, stool: { departedCount: GUT_POST_REQUEST_LIMITS.departedCount + 1 } },
      { ...validRequest, stool: {} },
    ]) {
      expect(() => parseGutPostRequest({ data, master: TEST_MASTER })).toThrow(expect.objectContaining({ code: "invalid-argument" }));
    }
    expect(
      parseGutPostRequest({
        data: { ...validRequest, walkMinutes: GUT_POST_REQUEST_LIMITS.walkMinutes, stool: { departedCount: GUT_POST_REQUEST_LIMITS.departedCount } },
        master: TEST_MASTER,
      }).walkMinutes,
    ).toBe(GUT_POST_REQUEST_LIMITS.walkMinutes);
  });
});

describe("keepAllowedGutPosts", () => {
  const now = new Date("2026-12-05T12:00:00Z");

  it("同梱のデータに無い菌の ID の投稿を捨てる", () => {
    expect(keepAllowedGutPosts({
      answer: { posts: [answerPost(), answerPost({ authorBacteriumID: "bacterium:unknown:x", text: "知らない菌" })] },
      bacteria: TEST_MASTER.bacteria,
      now,
    }).map((post) => post.text)).toEqual(["ごぼう きた"]);
  });

  it("禁止する語を含む投稿を捨てる", () => {
    expect(keepAllowedGutPosts({
      answer: {
        posts: [
          answerPost({ text: "ごぼうで便秘が治る" }),
          answerPost({ text: "免疫力アップ" }),
          answerPost({ authorName: "病院菌" }),
          answerPost({ text: "今日も 発酵 日和" }),
        ],
      },
      bacteria: TEST_MASTER.bacteria,
      now,
    }).map((post) => post.text)).toEqual(["今日も 発酵 日和"]);
  });

  it("禁止する語は、どれも 1 語だけで投稿を捨てさせる", () => {
    for (const word of FORBIDDEN_GUT_POST_WORDS) {
      expect(keepAllowedGutPosts({ answer: { posts: [answerPost({ text: `きょうは ${word}` })] }, bacteria: TEST_MASTER.bacteria, now }), word).toEqual([]);
    }
  });

  it("禁止する語に似ているが違う語は捨てない", () => {
    const nearTexts = ["効率よく 分解中", "改札 通過", "予定どおり 発酵", "健康 的な 繊維", "うっかり 寝坊"];
    expect(
      keepAllowedGutPosts({ answer: { posts: nearTexts.map((text) => answerPost({ text })) }, bacteria: TEST_MASTER.bacteria, now }).map(
        (post) => post.text,
      ),
    ).toEqual(nearTexts);
  });

  it("名前・@ の後ろ・本文の形が違う投稿を捨てる", () => {
    expect(keepAllowedGutPosts({
      answer: {
        posts: [
          answerPost({ authorHandle: "Bifido!" }),
          answerPost({ text: "   " }),
          answerPost({ text: "あ".repeat(141) }),
          answerPost({ authorName: "" }),
          "投稿",
        ],
      },
      bacteria: TEST_MASTER.bacteria,
      now,
    })).toEqual([]);
  });

  it(`多くても ${MAX_GENERATED_GUT_POSTS} 件にし、日時を答えの順に 1 分ずつ前にする`, () => {
    const posts = keepAllowedGutPosts({
      answer: { posts: Array.from({ length: MAX_GENERATED_GUT_POSTS + 2 }, (_, index) => answerPost({ text: `投稿 ${index}` })) },
      bacteria: TEST_MASTER.bacteria,
      now,
    });
    expect(posts).toHaveLength(MAX_GENERATED_GUT_POSTS);
    expect(posts[0].postedDateTime).toBe("2026-12-05T12:00:00.000Z");
    expect(posts[1].postedDateTime).toBe("2026-12-05T11:59:00.000Z");
    expect(new Set(posts.map((post) => post.id)).size).toBe(MAX_GENERATED_GUT_POSTS);
  });
});

describe("generateGutPosts", () => {
  it("残してよい投稿を返し、公開の投稿の保存に同じ投稿を渡す", async () => {
    const savePublishedGutPosts = vi.fn(async () => {});
    const result = await generateGutPosts({
      uid: "user-1",
      data: validRequest,
      dependencies: createTestAICallDependencies({ answer: { posts: [answerPost(), answerPost({ authorBacteriumID: "bacterium:unknown:x" })] } }),
      savePublishedGutPosts,
    });
    expect(result.status).toBe("ok");
    expect(result.status === "ok" && result.posts.map((post) => post.text)).toEqual(["ごぼう きた"]);
    // 作り始めた日時: 差し替えの dependencies.now() の日時
    expect(savePublishedGutPosts).toHaveBeenCalledWith("user-1", result.status === "ok" ? result.posts : [], new Date("2026-12-05T12:00:00Z"));
  });

  it("上限に達していると Claude を呼ばず、保存もせずに limitReached を返す", async () => {
    const dependencies = createTestAICallDependencies({ reserveResult: false });
    const savePublishedGutPosts = vi.fn(async () => {});
    await expect(generateGutPosts({ uid: "user-1", data: validRequest, dependencies, savePublishedGutPosts })).resolves.toEqual({
      status: "limitReached",
    });
    expect(dependencies.callClaudeJSON).not.toHaveBeenCalled();
    expect(savePublishedGutPosts).not.toHaveBeenCalled();
  });

  it("止める切り替えが入っていると、回数を予約せず Claude も呼ばずに limitReached を返す", async () => {
    const dependencies = createTestAICallDependencies({ inMaintenance: true });
    await expect(
      generateGutPosts({ uid: "user-1", data: validRequest, dependencies, savePublishedGutPosts: async () => {} }),
    ).resolves.toEqual({ status: "limitReached" });
    expect(dependencies.reserveAICall).not.toHaveBeenCalled();
    expect(dependencies.callClaudeJSON).not.toHaveBeenCalled();
  });

  it("Claude に送る記録に、お通じの形と実感が入らない", async () => {
    const dependencies = createTestAICallDependencies({ answer: { posts: [] } });
    await generateGutPosts({
      uid: "user-1",
      data: { ...validRequest, stool: { departedCount: 3, bristolScale: 6 }, feeling: "bad" },
      dependencies,
      savePublishedGutPosts: async () => {},
    });
    const sentText = JSON.stringify(dependencies.callClaudeJSON.mock.calls[0]);
    expect(sentText).not.toContain("bristolScale");
    expect(sentText).not.toContain("feeling");
    expect(sentText).toContain('\\"departedCount\\":3');
  });
});

describe("同梱のデータでの依頼の大きさと見本", () => {
  const master = loadMaster();

  it("見本の投稿は、どれも禁止する語を含まない (禁止する語の一覧が書き方の見本を消さない)", () => {
    for (const post of master.sampleGutPosts) {
      expect(FORBIDDEN_GUT_POST_WORDS.filter((word) => post.text.includes(word) || post.author.name.includes(word)), post.text).toEqual([]);
    }
  });

  it("記録の上限いっぱいの依頼の文が、1 回の文の上限 (バイト数) に収まる", () => {
    const longestFoodName = master.foods.reduce((longest, food) => (food.name.length > longest.length ? food.name : longest), "");
    const request = gutPostClaudeRequest({
      request: {
        meals: Array.from({ length: GUT_POST_REQUEST_LIMITS.meals }, () => ({ foodName: longestFoodName, grams: GUT_POST_REQUEST_LIMITS.grams })),
        walkMinutes: GUT_POST_REQUEST_LIMITS.walkMinutes,
        stool: { departedCount: GUT_POST_REQUEST_LIMITS.departedCount },
      },
      master,
    });
    expect(Buffer.byteLength(request.system + JSON.stringify(request.content) + JSON.stringify(request.schema))).toBeLessThanOrEqual(
      MAX_TEXT_INPUT_BYTES,
    );
  });
});
