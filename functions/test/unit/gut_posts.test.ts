import { describe, expect, it, vi } from "vitest";

import { MAX_TEXT_INPUT_BYTES, USER_DAILY_AI_CALL_LIMIT } from "../../src/ai_call_limit";
import {
  ADDITIONAL_GUT_POST_TOPICS,
  FORBIDDEN_GUT_POST_WORDS,
  GUT_POST_REQUEST_LIMITS,
  MAX_GENERATED_GUT_POSTS,
  foodNameWordsContainingForbiddenWord,
  generateGutPosts,
  gutPostClaudeRequest,
  keepAllowedGutPosts,
  parseGutPostRequest,
  parsePreviousGenerationCount,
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
  it("うんちの形と実感は、依頼に入っていても読まずに捨てる", () => {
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

describe("parsePreviousGenerationCount", () => {
  it("送らないアプリ (1.0 (9) まで) の依頼は 0 回として読む", () => {
    expect(parsePreviousGenerationCount(validRequest)).toBe(0);
  });

  it("0 以上の整数だけを受け付ける", () => {
    expect(parsePreviousGenerationCount({ ...validRequest, previousGenerationCount: 0 })).toBe(0);
    expect(parsePreviousGenerationCount({ ...validRequest, previousGenerationCount: 3 })).toBe(3);
    for (const previousGenerationCount of [-1, 1.5, "1", null]) {
      expect(() => parsePreviousGenerationCount({ ...validRequest, previousGenerationCount }), String(previousGenerationCount)).toThrow(
        expect.objectContaining({ code: "invalid-argument" }),
      );
    }
  });
});

describe("keepAllowedGutPosts", () => {
  const now = new Date("2026-12-05T12:00:00Z");

  it("同梱のデータに無い菌の ID の投稿を捨てる", () => {
    expect(keepAllowedGutPosts({
      answer: { posts: [answerPost(), answerPost({ authorBacteriumID: "bacterium:unknown:x", text: "知らない菌" })] },
      bacteria: TEST_MASTER.bacteria,
      foods: TEST_MASTER.foods,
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
          // 菌の個数は書かせない (issue #121)
          answerPost({ text: "うんちで 12 匹が旅立ち" }),
          answerPost({ text: "今日も 発酵 日和" }),
        ],
      },
      bacteria: TEST_MASTER.bacteria,
      foods: TEST_MASTER.foods,
      now,
    }).map((post) => post.text)).toEqual(["今日も 発酵 日和"]);
  });

  it("禁止する語は、どれも 1 語だけで投稿を捨てさせる", () => {
    for (const word of FORBIDDEN_GUT_POST_WORDS) {
      expect(keepAllowedGutPosts({ answer: { posts: [answerPost({ text: `きょうは ${word}` })] }, bacteria: TEST_MASTER.bacteria, foods: TEST_MASTER.foods, now }), word).toEqual([]);
    }
  });

  it("禁止する語に似ているが違う語は捨てない", () => {
    const nearTexts = ["効率よく 分解中", "改札 通過", "予定どおり 発酵", "健康 的な 繊維", "うっかり 寝坊", "引き続き 発酵"];
    expect(
      keepAllowedGutPosts({ answer: { posts: nearTexts.map((text) => answerPost({ text })) }, bacteria: TEST_MASTER.bacteria, foods: TEST_MASTER.foods, now }).map(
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
      foods: TEST_MASTER.foods,
      now,
    })).toEqual([]);
  });

  it(`多くても ${MAX_GENERATED_GUT_POSTS} 件にし、日時を答えの順に 1 分ずつ前にする`, () => {
    const posts = keepAllowedGutPosts({
      answer: { posts: Array.from({ length: MAX_GENERATED_GUT_POSTS + 2 }, (_, index) => answerPost({ text: `投稿 ${index}` })) },
      bacteria: TEST_MASTER.bacteria,
      foods: TEST_MASTER.foods,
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

  it("Claude に送る記録に、うんちの形と実感が入らない", async () => {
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

  it("その日の 2 回目からは、1 日の上限の回数まで、毎回違う話題を Claude に伝える。1 回目は話題を決めない", async () => {
    const sentTopics = await Promise.all(
      Array.from({ length: USER_DAILY_AI_CALL_LIMIT }, async (_, previousGenerationCount) => {
        const dependencies = createTestAICallDependencies({ answer: { posts: [] } });
        await generateGutPosts({
          uid: "user-1",
          data: { ...validRequest, previousGenerationCount },
          dependencies,
          savePublishedGutPosts: async () => {},
        });
        const sentText = JSON.stringify(dependencies.callClaudeJSON.mock.calls[0]);
        return ADDITIONAL_GUT_POST_TOPICS.filter((topic) => sentText.includes(topic));
      }),
    );
    expect(sentTopics[0]).toEqual([]);
    expect(sentTopics.slice(1).map((topics) => topics.length)).toEqual(Array.from({ length: USER_DAILY_AI_CALL_LIMIT - 1 }, () => 1));
    expect(new Set(sentTopics.slice(1).flat()).size).toBe(USER_DAILY_AI_CALL_LIMIT - 1);
  });

  it("回数が 0 の時は、今日の記録の文だけを送る (回数を送らない 1.0 (9) までのアプリへの指示を変えない)", () => {
    expect(gutPostClaudeRequest({ request: validRequest, previousGenerationCount: 0, master: TEST_MASTER }).content).toEqual([
      { type: "text", text: `宿主の今日の記録:\n${JSON.stringify(validRequest)}` },
    ]);
  });

  it("話題を使い切った後の回数 (日の区切りの違う時間帯) でも、話題を順に戻して伝える", () => {
    const requestText = (previousGenerationCount: number) =>
      JSON.stringify(gutPostClaudeRequest({ request: validRequest, previousGenerationCount, master: TEST_MASTER }));
    expect(requestText(ADDITIONAL_GUT_POST_TOPICS.length + 1)).toBe(requestText(1));
  });
});

describe("同梱のデータでの依頼の大きさと見本", () => {
  const master = loadMaster();

  it("見本の投稿は、どれも禁止する語を含まない (禁止する語の一覧が書き方の見本を消さない)", () => {
    for (const post of master.sampleGutPosts) {
      expect(FORBIDDEN_GUT_POST_WORDS.filter((word) => post.text.includes(word) || post.author.name.includes(word)), post.text).toEqual([]);
    }
  });

  it("指示の文に、stool.departedCount がうんちで旅立った菌の数の合計で、うんちの回数ではないことを書く (Swift の Private Cloud Compute の指示と同じ意味)", () => {
    expect(gutPostClaudeRequest({ request: validRequest, previousGenerationCount: 0, master: TEST_MASTER }).system.split("\n")).toContain(
      "記録の stool.departedCount は、その日のうんちで腸から外へ旅立った菌の数の合計です。うんちの回数ではありません。stool が null の日はうんちがありませんでした。",
    );
  });

  it("指示の文に、1 件の投稿の話題を 1 つか 2 つまでにすることを書く (owner の指定。issue #154。Swift の Private Cloud Compute の指示と同じ文)", () => {
    expect(gutPostClaudeRequest({ request: validRequest, previousGenerationCount: 0, master: TEST_MASTER }).system.split("\n")).toContain(
      "1 件の投稿に書く話題は 1 つか 2 つまでにしてください。食べたもの 1 つとその量、歩いた時間、うんちと旅立った菌、菌の感想を、それぞれ 1 つの話題と数えます。記録に話題が多い日は、1 件に詰めずに投稿を分けてください。",
    );
  });

  it("記録の上限いっぱいの依頼の文が、1 回の文の上限 (バイト数) に収まる", () => {
    const longestFoodName = master.foods.reduce((longest, food) => (food.name.length > longest.length ? food.name : longest), "");
    const request = gutPostClaudeRequest({
      request: {
        meals: Array.from({ length: GUT_POST_REQUEST_LIMITS.meals }, () => ({ foodName: longestFoodName, grams: GUT_POST_REQUEST_LIMITS.grams })),
        walkMinutes: GUT_POST_REQUEST_LIMITS.walkMinutes,
        stool: { departedCount: GUT_POST_REQUEST_LIMITS.departedCount },
      },
      // 3: 一番長い話題 (新しく来た菌の自己紹介と…) が入る回数
      previousGenerationCount: 3,
      master,
    });
    expect(Buffer.byteLength(request.system + JSON.stringify(request.content) + JSON.stringify(request.schema))).toBeLessThanOrEqual(
      MAX_TEXT_INPUT_BYTES,
    );
  });
});

describe("同梱の食材の名前の中の禁止する語 (issue #127)", () => {
  const master = loadMaster();
  const now = new Date("2026-12-05T12:00:00Z");

  /** `posts` (本文か書き手の名前を変えた投稿) を、同梱の食材の一覧で残す判定に当て、残った投稿を返す */
  function kept(posts: Record<string, unknown>[]) {
    return keepAllowedGutPosts({ answer: { posts: posts.map((post) => answerPost(post)) }, bacteria: TEST_MASTER.bacteria, foods: master.foods, now });
  }

  /** `texts` を本文にした投稿のうち、残ったものの本文を返す */
  function keptTexts(texts: string[]): string[] {
    return kept(texts.map((text) => ({ text }))).map((post) => post.text);
  }

  it("禁止する語を数えない食材の名前の語は、同梱の食材の名前を空白で区切った語のうち禁止する語を含むもので、長い順 (同じ長さは UTF-16 の並びの順) (食材を足して増えた時はここで気づく)", () => {
    expect(foodNameWordsContainingForbiddenWord(master.foods)).toEqual(["もろこしらくがん", "がんもどき", "りゅうがん", "麦らくがん", "とうがん", "らくがん"]);
  });

  it("がんもどき・とうがん・りゅうがん・らくがんを、行頭・空白・改行・記号 (絵文字を含む)・助詞の後に書いた投稿は残す", () => {
    const texts = [
      "がんもどき きた",
      "とうがん\nうまい",
      "りゅうがん 甘い",
      "【速報】らくがん 着弾",
      "麦らくがん と もろこしらくがん",
      "宿主のとうがん 届いた",
      "今日はがんもどきとりゅうがん",
      "🥣とうがん",
    ];
    expect(keptTexts(texts)).toEqual(texts);
  });

  it("病名の「がん」は、食材の名前と並んでいても、食材の名前を含んでいても捨てる", () => {
    expect(
      keptTexts([
        "とうがん 食べて がんが 消えた",
        "がんもどきで がん予防",
        "胃がん",
        "乳がん",
        "がんに なる",
        "らくがんで 病気 知らず",
        "いんとうがん",
        "こうとうがん こわい",
        "乳がんもどき",
        "胃がんもどき",
      ]),
    ).toEqual([]);
  });

  it("食材の名前を消した前後の字をつなげて、禁止する語にしない", () => {
    // 「や」+「とうがん」+「せ」: 食材の名前を空の文字にするとつながって「やせ」になる
    expect(keptTexts(["やとうがんせ"])).toEqual(["やとうがんせ"]);
  });

  it("書き手の名前にも同じく当てる: 食材の名前は数えず、食材の名前を含む病名は捨てる", () => {
    expect(kept([{ authorName: "ビフィズス菌@とうがん好き" }, { authorName: "ビフィズス菌@いんとうがん" }]).map((post) => post.authorName)).toEqual([
      "ビフィズス菌@とうがん好き",
    ]);
  });
});
