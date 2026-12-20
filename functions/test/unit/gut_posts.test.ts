import { describe, expect, it } from "vitest";

import { FORBIDDEN_GUT_POST_WORDS, MAX_GENERATED_GUT_POSTS, foodNameWordsContainingForbiddenWord, keepAllowedGutPosts } from "../../src/gut_posts";
import { loadMaster } from "../../src/master";
import { TEST_MASTER } from "../support/master";

/** 投稿 1 件の答え。引数で一部を差し替える */
function answerPost(overrides: Record<string, unknown> = {}) {
  return { authorName: "ビフィズス菌@意識高い系", authorHandle: "bifido", authorBacteriumID: "bacterium:test:bifido", text: "ごぼう きた", ...overrides };
}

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

describe("同梱の見本の投稿", () => {
  const master = loadMaster();

  it("見本の投稿は、どれも禁止する語を含まない (禁止する語の一覧が書き方の見本を消さない)", () => {
    for (const post of master.sampleGutPosts) {
      expect(FORBIDDEN_GUT_POST_WORDS.filter((word) => post.text.includes(word) || post.author.name.includes(word)), post.text).toEqual([]);
    }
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
