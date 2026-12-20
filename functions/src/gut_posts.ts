import { randomUUID } from "node:crypto";

import type { Bacterium, Food } from "./master";

// 端末が Private Cloud Compute で作った菌の投稿を、公開の投稿として受け取る前に確かめる値と関数 (submitGutPosts が使う。issue #147)。

/**
 * うんちの知らせ (`noticeStool`) で受け取る、旅立った菌の数の上限。1,000,000: アプリが出す数 (集めた菌の数の割合) より十分大きい
 */
export const MAX_DEPARTED_COUNT = 1_000_000;

/** 端末が作った菌の投稿 1 件 (callable `submitGutPosts` で受け取り、検査を通ったもの)。 */
export interface GeneratedGutPost {
  /** 投稿の ID */
  id: string;
  /** 投稿した菌の名前 (例: ビフィズス菌@意識高い系) */
  authorName: string;
  /** @ の後ろ (英小文字・数字・_) */
  authorHandle: string;
  /** 同梱の菌の ID */
  authorBacteriumID: string;
  /** 本文。改行を含む */
  text: string;
  /** 投稿した日時 (ISO 8601) */
  postedDateTime: string;
}

/** 1 回に受け取る投稿の数の上限。8: 腸内SNS を開いた時に並べる見本の投稿の数 (Kingram/Resources/Tuning.json の既定) と同じ */
export const MAX_GENERATED_GUT_POSTS = 8;

/** 投稿の文の長さの上限 (文字)。140: 見本の投稿 (SampleGutPosts.json) の一番長いものの倍より長く、タイムラインの 1 件に収まる長さ */
const MAX_GUT_POST_TEXT_LENGTH = 140;

/**
 * 投稿に含めてはいけない語。`documents/PROJECT.md`「表現の制約」(病名・利用者本人への効果の断定・予防や改善の断定を書かない) を
 * 文字列で見分けられる形にしたものと、菌の個数の単位「匹」(菌の具体的な個数を画面に出さない。issue #121)。含む投稿は捨てる
 * (同梱の食材の名前の中のもの (がんもどきの「がん」等) は数えない。`containsForbiddenGutPostWord`)。
 * 見本の投稿 (SampleGutPosts.json) がどれも含まないことを単体テストで確かめる
 */
export const FORBIDDEN_GUT_POST_WORDS = [
  "治",
  "予防",
  "改善",
  "効く",
  "効い",
  "効果",
  "病",
  "症",
  "がん",
  "癌",
  "糖尿",
  "血圧",
  "血糖",
  "コレステロール",
  "肥満",
  "うつ",
  "診断",
  "痩せ",
  "やせ",
  "ダイエット",
  "デトックス",
  "免疫力",
  "健康に",
  "便秘",
  "下痢",
  "匹",
] as const;

/**
 * `foods` の名前を空白で区切った語のうち、投稿に含めてはいけない語 (`FORBIDDEN_GUT_POST_WORDS`) を含むものを、重なりなく長い順に返す
 * (例: 同梱の「とうがん 果実 生」の「とうがん」)。投稿の本文に食材の名前を書く時は区切った語の形で書くため (issue #127)。
 * 長い順なのは、長い語 (麦らくがん) の中の短い語 (らくがん) を先に見ると、直前の字 (麦) で食材の名前と見なせなくなるため。
 * 同じ長さの語は UTF-16 の並びの順にする (端末の道と同じ順にするため)
 */
export function foodNameWordsContainingForbiddenWord(foods: Food[]): string[] {
  return [...new Set(foods.flatMap((food) => food.name.split(/\s+/)))]
    .filter((word) => FORBIDDEN_GUT_POST_WORDS.some((forbiddenWord) => word.includes(forbiddenWord)))
    .sort((left, right) => right.length - left.length || Number(left > right) - Number(left < right));
}

/**
 * 食材の名前の語の直前にあってよいひらがな (助詞)。これ以外のひらがな・漢字・カタカナが直前にある時は、病名の一部 (いんとうがん・乳がんもどき) と
 * 区別できないため、食材の名前と見なさない (issue #127)。見本の投稿 (SampleGutPosts.json) は食材の名前を行頭・空白・記号・助詞の後に書く
 */
const PARTICLES_BEFORE_FOOD_NAME = "はのをがでにともやへ";

/**
 * `preceding` (語の前に書いた文字列) の後ろに書いた語を、食材の名前と見なしてよいかを返す。
 * 最後の字はコードポイントで見る (絵文字 🥣 のようなサロゲートの対を、後ろ半分の 1 単位だけで見ると記号と分からないため)
 */
function canPrecedeFoodNameWord(preceding: string): boolean {
  return preceding === "" || /[\s\p{P}\p{S}]$/u.test(preceding) || PARTICLES_BEFORE_FOOD_NAME.includes(preceding.at(-1) ?? "");
}

/**
 * `value` の中の `foodNameWord` のうち、直前の字が `canPrecedeFoodNameWord` に当たるものを空白 1 つに置き換えた文字列を返す。
 * 空白にするのは、空の文字にすると前後の字がつながり、別の禁止する語 (「や」+「せ」) ができるため
 */
function replacingFoodNameWord(value: string, foodNameWord: string): string {
  return value
    .split(foodNameWord)
    .reduce((result, part, index) => (index === 0 ? part : result + (canPrecedeFoodNameWord(result) ? " " : foodNameWord) + part), "");
}

/**
 * 投稿の本文か書き手の名前が、投稿に含めてはいけない語 (`FORBIDDEN_GUT_POST_WORDS`) を 1 つでも含むかを返す。
 * `foods` の名前の語 (`foodNameWordsContainingForbiddenWord`) のうち、行頭・空白・記号・助詞の後に書いたものの中にある禁止する語は数えない
 * (がんもどきの「がん」を病名として扱わないため。issue #127)
 */
export function containsForbiddenGutPostWord({ text, authorName, foods }: { text: string; authorName: string; foods: Food[] }): boolean {
  const foodNameWords = foodNameWordsContainingForbiddenWord(foods);
  return [text, authorName].some((value) => {
    const valueWithoutFoodNames = foodNameWords.reduce(replacingFoodNameWord, value);
    return FORBIDDEN_GUT_POST_WORDS.some((word) => valueWithoutFoodNames.includes(word));
  });
}

/**
 * 端末から受け取った答えの `posts` から、残してよい投稿だけを答えの順で返す (多くても MAX_GENERATED_GUT_POSTS 件)。
 * 捨てる投稿: 書き手の菌の ID が同梱の一覧に無い、禁止する語を含む (`foods` の名前の中のものは数えない)、名前・本文が空か長すぎる、形が違う。
 * 投稿の ID と日時を付ける。日時は答えの順に `now` から 1 分ずつ前にする (タイムラインを答えの順のまま新しい順に並べるため)
 */
export function keepAllowedGutPosts({
  answer,
  bacteria,
  foods,
  now,
}: {
  answer: unknown;
  bacteria: Bacterium[];
  foods: Food[];
  now: Date;
}): GeneratedGutPost[] {
  const posts = (answer as { posts?: unknown } | null)?.posts;
  if (!Array.isArray(posts)) {
    return [];
  }
  const knownBacteriumIDs = new Set(bacteria.map((bacterium) => bacterium.id));
  return posts
    .filter((post: unknown): post is Omit<GeneratedGutPost, "id" | "postedDateTime"> => {
      const { authorName, authorHandle, authorBacteriumID, text } = (post ?? {}) as Record<string, unknown>;
      return (
        typeof authorName === "string" &&
        authorName.length > 0 &&
        // 40 文字: 見本の投稿の名前 (一番長いもので 14 文字) の倍より長く、タイムラインの 1 行に収まる長さ
        authorName.length <= 40 &&
        typeof authorHandle === "string" &&
        // 30 文字: 見本の @ の後ろ (一番長いもので 15 文字) の倍
        /^[a-z0-9_]{1,30}$/.test(authorHandle) &&
        typeof authorBacteriumID === "string" &&
        knownBacteriumIDs.has(authorBacteriumID) &&
        typeof text === "string" &&
        text.trim().length > 0 &&
        text.length <= MAX_GUT_POST_TEXT_LENGTH &&
        !containsForbiddenGutPostWord({ text, authorName, foods })
      );
    })
    .slice(0, MAX_GENERATED_GUT_POSTS)
    .map((post, index) => ({
      id: randomUUID(),
      authorName: post.authorName,
      authorHandle: post.authorHandle,
      authorBacteriumID: post.authorBacteriumID,
      text: post.text,
      postedDateTime: new Date(now.getTime() - index * 60 * 1000).toISOString(),
    }));
}
