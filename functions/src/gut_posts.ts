import { randomUUID } from "node:crypto";

import { HttpsError } from "firebase-functions/v2/https";

import { type AICallDependencies, isAICallAvailable, type LimitReachedResult } from "./ai_call_dependencies";
import type { ClaudeJSONRequest } from "./claude";
import type { Bacterium, Food, Master } from "./master";

/**
 * 投稿の生成の依頼 (callable `generateGutPosts` の data)。その日の記録の一部で、送る情報は owner の決定 (issue #21) のとおり。
 * うんちの形と実感は受け取らない (この型に置き場が無く、data に入っていても読まない)。
 */
export interface GutPostRequest {
  /** 食べたもの。食材の名前と、量 (g。入れていない時は null) */
  meals: { foodName: string; grams: number | null }[];
  /** 歩いた分数の合計 */
  walkMinutes: number;
  /** うんちがあった時だけ、旅立った菌の数。無い日は null */
  stool: { departedCount: number } | null;
}

/**
 * 依頼の値の上限。Claude に送る文の大きさ (ai_call_limit.ts の MAX_TEXT_INPUT_BYTES) を決まった範囲に収めるために置く。
 * 食べたもの 30 件: 1 日 3 食で 1 食 10 食材まで。量 10,000 g と歩いた分数 1,440 分 (24 時間) は、1 日に記録しうる値の上限。
 * 旅立った菌の数 1,000,000: アプリが出す数 (集めた菌の数の割合) より十分大きい
 */
export const GUT_POST_REQUEST_LIMITS = { meals: 30, grams: 10_000, walkMinutes: 1_440, departedCount: 1_000_000 } as const;

/** AI が作った菌の投稿 1 件 (callable `generateGutPosts` の答えの 1 件)。 */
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

/** 投稿の生成の答え。上限に達した時は LimitReachedResult。 */
export type GutPostResult = { status: "ok"; posts: GeneratedGutPost[] } | LimitReachedResult;

/** 1 回に返す投稿の数の上限。8: 腸内SNS を開いた時に並べる見本の投稿の数 (Kingram/Resources/Tuning.json の既定) と同じ */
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
 * その日の 2 回目からの生成で、中心に書かせる話題 (回数ごとに順に使う)。前の投稿の本文を端末から受け取って避けさせる形にしない:
 * 端末が送った文が Claude への指示に混ざり、公開の投稿に好きな文を書かせられるため。
 * 9 個: 1 人 1 日の呼び出しの上限 (ai_call_limit.ts の USER_DAILY_AI_CALL_LIMIT の 10 回) から、話題を決めない 1 回目を除いた数。端末が 1 回ずつ受け取る間は、1 日の中で同じ話題に戻らない (前の答えを受け取る前に次を頼んだ時は、両方に同じ回数が届いて同じ話題になる。端末がその日の投稿を捨てる公開の切り替え・データの全削除の後は、回数が 0 に戻る)
 */
export const ADDITIONAL_GUT_POST_TOPICS = [
  "菌どうしの言い合い",
  "宿主の今日の記録の実況",
  "新しく来た菌の自己紹介と、それを迎える古株",
  "腸の中の部屋探しと引っ越し",
  "腸の中の仕事のシフトと残業",
  "昔の腸を懐かしむ話",
  "腸の中のうわさ話",
  "腸の中のお祭りの準備",
  "明日の食事の予想",
] as const;

/** 数が整数で `0` 以上 `max` 以下かを返す */
function isIntegerWithin(value: unknown, max: number): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= 0 && value <= max;
}

/**
 * callable の data を投稿の生成の依頼として読む。食材の名前が同梱の一覧に無い時と、値が上限の外の時は HttpsError("invalid-argument") を投げる。
 * 依頼に入っているほかの項目 (うんちの形・実感など) は読まずに捨てる
 */
export function parseGutPostRequest({ data, master }: { data: unknown; master: Master }): GutPostRequest {
  const record = (data ?? {}) as { meals?: unknown; walkMinutes?: unknown; stool?: unknown };
  const foodNames = new Set(master.foods.map((food) => food.name));
  if (!Array.isArray(record.meals) || record.meals.length > GUT_POST_REQUEST_LIMITS.meals) {
    throw new HttpsError("invalid-argument", "meals must be an array within the limit");
  }
  const meals = record.meals.map((meal: unknown) => {
    const { foodName, grams } = (meal ?? {}) as { foodName?: unknown; grams?: unknown };
    if (typeof foodName !== "string" || !foodNames.has(foodName)) {
      throw new HttpsError("invalid-argument", "foodName must be a bundled food name");
    }
    if (grams !== null && !(typeof grams === "number" && grams > 0 && grams <= GUT_POST_REQUEST_LIMITS.grams)) {
      throw new HttpsError("invalid-argument", "grams must be null or a positive number within the limit");
    }
    return { foodName, grams };
  });
  if (!isIntegerWithin(record.walkMinutes, GUT_POST_REQUEST_LIMITS.walkMinutes)) {
    throw new HttpsError("invalid-argument", "walkMinutes must be an integer within the limit");
  }
  if (record.stool === null) {
    return { meals, walkMinutes: record.walkMinutes, stool: null };
  }
  const departedCount = (record.stool as { departedCount?: unknown } | undefined)?.departedCount;
  if (!isIntegerWithin(departedCount, GUT_POST_REQUEST_LIMITS.departedCount)) {
    throw new HttpsError("invalid-argument", "stool must be null or have an integer departedCount within the limit");
  }
  return { meals, walkMinutes: record.walkMinutes, stool: { departedCount } };
}

/**
 * callable の data から、その日に既に投稿を作った回数 (`previousGenerationCount`) を読む。1.0 (9) までのアプリは送らないため、無い時は 0 (話題を決めない 1 回目と同じ) とする。
 * 0 以上の整数でない時は HttpsError("invalid-argument") を投げる。呼び出しの回数の上限はこの値ではなくサーバーが数えた回数で決める (ai_call_limit.ts)
 */
export function parsePreviousGenerationCount(data: unknown): number {
  const previousGenerationCount = (data as { previousGenerationCount?: unknown } | null | undefined)?.previousGenerationCount;
  if (previousGenerationCount === undefined) {
    return 0;
  }
  if (!isIntegerWithin(previousGenerationCount, Number.MAX_SAFE_INTEGER)) {
    throw new HttpsError("invalid-argument", "previousGenerationCount must be a non-negative integer");
  }
  return previousGenerationCount;
}

/** その日の記録から、菌たちの投稿を作らせる依頼を作る。`previousGenerationCount` (その日に既に作った回数) が 1 以上の時は、前の回と違う話題を中心に書かせる */
export function gutPostClaudeRequest({
  request,
  previousGenerationCount,
  master,
}: {
  request: GutPostRequest;
  previousGenerationCount: number;
  master: Master;
}): ClaudeJSONRequest {
  const samplePosts = master.sampleGutPosts
    .filter((post) => post.author.bacteriumID !== undefined)
    .map((post) => ({ authorName: post.author.name, authorHandle: post.author.handle, authorBacteriumID: post.author.bacteriumID, text: post.text }));
  return {
    system: [
      "あなたは、利用者 (宿主) の腸に住む腸内細菌たちになりきって、SNS に投稿を書く係です。",
      "宿主の今日の記録を話題に、立場の違う菌たちが好き勝手に、短く、くすっと笑える投稿を書いてください。",
      `投稿は 5 件から ${MAX_GENERATED_GUT_POSTS} 件にしてください。1 件の本文は ${MAX_GUT_POST_TEXT_LENGTH} 文字以内で、改行を入れてもかまいません。`,
      "書き手は渡された菌の一覧の中からだけ選び、authorBacteriumID にその ID を入れてください。authorName は菌の名前に @ や括弧で立場を足したもの、authorHandle は英小文字・数字・_ だけの短い名前にしてください。",
      "1 件の投稿に書く話題は 1 つか 2 つまでにしてください。食べたもの 1 つとその量、歩いた時間、うんちと旅立った菌、菌の感想を、それぞれ 1 つの話題と数えます。記録に話題が多い日は、1 件に詰めずに投稿を分けてください。",
      "書き方は見本の投稿に合わせてください。句読点はなるべく使わず、改行と空白で区切ってください。",
      "次のことは書かないでください: 病名、宿主の体への効果の断定、病気の予防や体調の改善の断定、腸の状態を測ったように見える言い方、アドバイス。",
      "記録の stool.departedCount は、その日のうんちで腸から外へ旅立った菌の数の合計です。うんちの回数ではありません。stool が null の日はうんちがありませんでした。",
      "菌の数 (何匹か) は書かないでください。旅立った菌の数が記録にあっても、数ではなく様子で書いてください。",
      `菌の一覧 (ID と名前):\n${master.bacteria.map((bacterium) => `${bacterium.id} ${bacterium.name}`).join("\n")}`,
      `見本の投稿:\n${JSON.stringify(samplePosts)}`,
    ].join("\n"),
    content: [
      { type: "text", text: `宿主の今日の記録:\n${JSON.stringify(request)}` },
      ...(previousGenerationCount === 0
        ? []
        : [
            {
              type: "text" as const,
              text: `今日の投稿は前にも書いてもらいました。前と同じ話の繰り返しにならないよう、今回は今日の記録を話題にしながら「${ADDITIONAL_GUT_POST_TOPICS[(previousGenerationCount - 1) % ADDITIONAL_GUT_POST_TOPICS.length]}」を中心に書いてください。`,
            },
          ]),
    ],
    schema: {
      type: "object",
      properties: {
        posts: {
          type: "array",
          items: {
            type: "object",
            properties: {
              authorName: { type: "string" },
              authorHandle: { type: "string" },
              authorBacteriumID: { type: "string", enum: master.bacteria.map((bacterium) => bacterium.id) },
              text: { type: "string" },
            },
            required: ["authorName", "authorHandle", "authorBacteriumID", "text"],
            additionalProperties: false,
          },
        },
      },
      required: ["posts"],
      additionalProperties: false,
    },
  };
}

/**
 * Claude の答えの `posts` から、残してよい投稿だけを答えの順で返す (多くても MAX_GENERATED_GUT_POSTS 件)。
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

/**
 * その日の記録から菌たちの投稿を作って返す。腸を公開している利用者なら、作った投稿を `savePublishedGutPosts` で公開の投稿にも保存する
 * (作り始めた日時を渡す。`savePublishedGutPosts` の説明)。
 * メンテナンス中か上限に達していれば、Claude を呼ばずに limitReached を返す。
 * Claude が答えなかった時は HttpsError("aborted") を投げる。
 */
export async function generateGutPosts({
  uid,
  data,
  dependencies,
  savePublishedGutPosts,
}: {
  uid: string;
  data: unknown;
  dependencies: AICallDependencies;
  savePublishedGutPosts: (uid: string, posts: GeneratedGutPost[], generationStartedDateTime: Date) => Promise<void>;
}): Promise<GutPostResult> {
  const generationStartedDateTime = dependencies.now();
  const request = parseGutPostRequest({ data, master: dependencies.master });
  const previousGenerationCount = parsePreviousGenerationCount(data);
  if (!(await isAICallAvailable({ uid, dependencies }))) {
    return { status: "limitReached" };
  }
  const answer = await dependencies.callClaudeJSON(gutPostClaudeRequest({ request, previousGenerationCount, master: dependencies.master }));
  if (answer === null) {
    throw new HttpsError("aborted", "Claude declined to write posts");
  }
  const posts = keepAllowedGutPosts({ answer, bacteria: dependencies.master.bacteria, foods: dependencies.master.foods, now: dependencies.now() });
  await savePublishedGutPosts(uid, posts, generationStartedDateTime);
  return { status: "ok", posts };
}
