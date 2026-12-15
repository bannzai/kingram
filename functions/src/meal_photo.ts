import { HttpsError } from "firebase-functions/v2/https";

import { type AICallDependencies, isAICallAvailable, type LimitReachedResult } from "./ai_call_dependencies";
import type { ClaudeJSONRequest } from "./claude";
import type { Food } from "./master";

/** 写真の解析の依頼 (callable `analyzeMealPhoto` の data)。写真はサーバーに保存しない。 */
export interface MealPhotoRequest {
  /** 写真の JPEG を base64 にしたもの */
  imageBase64: string;
}

/** 写真の解析の答え。上限に達した時は LimitReachedResult。 */
export type MealPhotoResult = { status: "ok"; foodIDs: string[] } | LimitReachedResult;

/**
 * 受け取る写真の base64 の長さの上限。2,000,000 文字 (約 1.5 MB): アプリは長辺 1092px の JPEG に縮めて送り (数百 KB)、
 * Claude の API の画像 1 枚の上限 (5 MB) より十分小さい
 */
export const MAX_MEAL_PHOTO_BASE64_LENGTH = 2_000_000;

/** callable の data を写真の解析の依頼として読む。形が違う時は HttpsError("invalid-argument") を投げる */
export function parseMealPhotoRequest(data: unknown): MealPhotoRequest {
  const imageBase64 = (data as { imageBase64?: unknown } | null)?.imageBase64;
  if (typeof imageBase64 !== "string" || imageBase64.length === 0 || imageBase64.length > MAX_MEAL_PHOTO_BASE64_LENGTH) {
    throw new HttpsError("invalid-argument", "imageBase64 must be a non-empty base64 string within the size limit");
  }
  return { imageBase64 };
}

/**
 * 写真に写っている食材を、同梱の食材の一覧から選ばせる依頼を作る。
 * 答えは、写っている食べ物ごとの「見えたとおりの名前」と「一覧の同じ食材の ID (無ければ null)」の組の並び (`seenFoods`)。
 * 一覧の ID だけを選ばせると、一覧に無い食べ物 (その時は一覧に無かったレタス等) を見た目の似た一覧の食材に置き換えて返したため
 * (本番の見本の写真の確認で、焼き鮭の写真にアスパラガスを 4 回中 3 回返した。https://github.com/bannzai/kingram/issues/28 )、
 * 一覧に無い食べ物にも名前を付けて null の置き場を作る。
 */
export function mealPhotoClaudeRequest({ imageBase64, foods }: { imageBase64: string; foods: Food[] }): ClaudeJSONRequest {
  return {
    system: [
      "あなたは食事の写真に写っている食材を見分ける係です。",
      "まず、写真に写っている食べ物を 1 つずつ、見えたとおりの名前で seenFoods に並べてください。一覧に無い食べ物 (レモン・ベーコン・パセリ等) も並べます。",
      "次に、それぞれの食べ物について、渡された食材の一覧に同じ食材があればその ID を foodID に入れ、無ければ null にしてください。見た目が似ているだけの別の食材の ID を入れないでください。",
      "写っているか分からない食材と、ソースや衣の中に入っているかもしれないという推測でしか言えない食材は並べないでください。",
      "汁や料理に溶けて形が見えなくても、写っている料理に必ず使われる食材は、写っている食材として並べてください (例: みそ汁のみそ)。",
      "食べ物が写っていない時は空の並びを返してください。",
    ].join("\n"),
    content: [
      { type: "image", source: { type: "base64", media_type: "image/jpeg", data: imageBase64 } },
      { type: "text", text: `食材の一覧 (ID と名前):\n${foods.map((food) => `${food.id} ${food.name}`).join("\n")}` },
    ],
    schema: {
      type: "object",
      properties: {
        seenFoods: {
          type: "array",
          items: {
            type: "object",
            properties: {
              name: { type: "string" },
              foodID: { anyOf: [{ type: "string", enum: foods.map((food) => food.id) }, { type: "null" }] },
            },
            required: ["name", "foodID"],
            additionalProperties: false,
          },
        },
      },
      required: ["seenFoods"],
      additionalProperties: false,
    },
  };
}

/** Claude の答えの `seenFoods` の `foodID` から、同梱の食材の一覧にある ID だけを、重ねずに答えの順で返す。形が違う答えは空にする */
export function keepKnownFoodIDs({ answer, foods }: { answer: unknown; foods: Food[] }): string[] {
  const seenFoods = (answer as { seenFoods?: unknown } | null)?.seenFoods;
  if (!Array.isArray(seenFoods)) {
    return [];
  }
  const knownFoodIDs = new Set(foods.map((food) => food.id));
  return [
    ...new Set(
      seenFoods
        .map((seenFood) => (seenFood as { foodID?: unknown } | null)?.foodID)
        .filter((foodID): foodID is string => typeof foodID === "string" && knownFoodIDs.has(foodID)),
    ),
  ];
}

/**
 * 写真から食材の候補を返す。メンテナンス中か上限に達していれば、Claude を呼ばずに limitReached を返す。
 * Claude が答えなかった時は HttpsError("aborted") を投げる。
 */
export async function analyzeMealPhoto({
  uid,
  data,
  dependencies,
}: {
  uid: string;
  data: unknown;
  dependencies: AICallDependencies;
}): Promise<MealPhotoResult> {
  const request = parseMealPhotoRequest(data);
  if (!(await isAICallAvailable({ uid, dependencies }))) {
    return { status: "limitReached" };
  }
  // 候補は 1 品ずつ選んだ食材だけにする。成分表から作った 1,300 品目を超える食材を全て渡すと、1 回の依頼の文と答えの形の enum が大きくなり、似た名前の食材の取り違えも増えるため (issue #122。documents/DIRECTION.md の 2026-12-15 の行)
  const foods = dependencies.master.foods.filter((food) => food.isCommon);
  const answer = await dependencies.callClaudeJSON(mealPhotoClaudeRequest({ imageBase64: request.imageBase64, foods }));
  if (answer === null) {
    throw new HttpsError("aborted", "Claude declined to analyze the photo");
  }
  return { status: "ok", foodIDs: keepKnownFoodIDs({ answer, foods }) };
}
