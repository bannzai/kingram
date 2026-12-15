import { describe, expect, it } from "vitest";

import type { ClaudeJSONRequest } from "../../src/claude";

import { MAX_MEAL_PHOTO_BASE64_LENGTH, analyzeMealPhoto, keepKnownFoodIDs, mealPhotoClaudeRequest } from "../../src/meal_photo";
import { createTestAICallDependencies } from "../support/ai_call_dependencies";
import { TEST_MASTER } from "../support/master";

describe("keepKnownFoodIDs", () => {
  it("一覧に無い食べ物 (foodID が null) と同梱の一覧に無い ID を捨て、残りの ID を答えの順で返す", () => {
    expect(
      keepKnownFoodIDs({
        answer: {
          seenFoods: [
            { name: "納豆", foodID: "food:test:natto" },
            { name: "レモン", foodID: null },
            { name: "ラーメン", foodID: "food:unknown:ramen" },
            { name: "ごぼう", foodID: "food:test:burdock" },
          ],
        },
        foods: TEST_MASTER.foods,
      }),
    ).toEqual(["food:test:natto", "food:test:burdock"]);
  });

  it("同じ ID は 1 つにまとめる", () => {
    expect(
      keepKnownFoodIDs({
        answer: {
          seenFoods: [
            { name: "納豆", foodID: "food:test:natto" },
            { name: "ひきわり納豆", foodID: "food:test:natto" },
          ],
        },
        foods: TEST_MASTER.foods,
      }),
    ).toEqual(["food:test:natto"]);
  });

  it("形が違う答えは空にする", () => {
    expect(keepKnownFoodIDs({ answer: { seenFoods: "food:test:natto" }, foods: TEST_MASTER.foods })).toEqual([]);
    expect(keepKnownFoodIDs({ answer: null, foods: TEST_MASTER.foods })).toEqual([]);
    expect(keepKnownFoodIDs({ answer: { seenFoods: [1, null, { name: "納豆", foodID: 1 }] }, foods: TEST_MASTER.foods })).toEqual([]);
    expect(keepKnownFoodIDs({ answer: { foodIDs: ["food:test:natto"] }, foods: TEST_MASTER.foods })).toEqual([]);
  });
});

describe("mealPhotoClaudeRequest", () => {
  it("指示に、見えた食べ物を名前で並べてから一覧の ID か null を入れることと、溶けて見えない食材を並べることを含める (DIRECTION.md の 2026-12-08 の決定)", () => {
    const { system } = mealPhotoClaudeRequest({ imageBase64: "AAAA", foods: TEST_MASTER.foods });
    expect(system).toContain("見えたとおりの名前で seenFoods に並べてください。一覧に無い食べ物 (レモン・ベーコン・パセリ等) も並べます");
    expect(system).toContain("一覧に同じ食材があればその ID を foodID に入れ、無ければ null にしてください");
    expect(system).toContain("見た目が似ているだけの別の食材の ID を入れないでください");
    expect(system).toContain("写っている料理に必ず使われる食材は、写っている食材として並べてください (例: みそ汁のみそ)");
    expect(system).toContain("推測でしか言えない食材は並べないでください");
  });

  it("答えの形で、foodID を同梱の一覧の ID か null だけに限り、名前を必ず書かせる", () => {
    const request = mealPhotoClaudeRequest({ imageBase64: "AAAA", foods: TEST_MASTER.foods });
    expect(request.schema).toMatchObject({
      required: ["seenFoods"],
      properties: {
        seenFoods: {
          items: {
            required: ["name", "foodID"],
            properties: {
              name: { type: "string" },
              foodID: { anyOf: [{ type: "string", enum: ["food:test:burdock", "food:test:natto", "food:test:generated-yam"] }, { type: "null" }] },
            },
          },
        },
      },
    });
    expect(request.content[0]).toMatchObject({ type: "image", source: { type: "base64", media_type: "image/jpeg", data: "AAAA" } });
  });
});

describe("analyzeMealPhoto", () => {
  it("Claude の答えから、一覧にある食材の ID だけを返す", async () => {
    const dependencies = createTestAICallDependencies({
      answer: {
        seenFoods: [
          { name: "ごぼう", foodID: "food:test:burdock" },
          { name: "知らない食材", foodID: "food:unknown:x" },
          { name: "レモン", foodID: null },
        ],
      },
    });
    await expect(analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies })).resolves.toEqual({
      status: "ok",
      foodIDs: ["food:test:burdock"],
    });
    expect(dependencies.reserveAICall).toHaveBeenCalledWith("user-1");
    expect(dependencies.callClaudeJSON).toHaveBeenCalledTimes(1);
  });

  it("Claude に渡す候補は 1 品ずつ選んだ食材 (isCommon) だけで、成分表から作った食材の ID が答えに入っても捨てる (issue #122)", async () => {
    const dependencies = createTestAICallDependencies({
      answer: {
        seenFoods: [
          { name: "長いも", foodID: "food:test:generated-yam" },
          { name: "納豆", foodID: "food:test:natto" },
        ],
      },
    });
    await expect(analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies })).resolves.toEqual({
      status: "ok",
      foodIDs: ["food:test:natto"],
    });
    const [request] = dependencies.callClaudeJSON.mock.calls[0] as unknown as [ClaudeJSONRequest];
    expect(request.schema).toMatchObject({
      properties: { seenFoods: { items: { properties: { foodID: { anyOf: [{ enum: ["food:test:burdock", "food:test:natto"] }, { type: "null" }] } } } } },
    });
    expect(JSON.stringify(request.content)).not.toContain("やまのいも 塊根 生");
    expect(JSON.stringify(request.content)).toContain("food:test:natto 納豆");
  });

  it("上限に達していると Claude を呼ばずに limitReached を返す", async () => {
    const dependencies = createTestAICallDependencies({ reserveResult: false });
    await expect(analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies })).resolves.toEqual({
      status: "limitReached",
    });
    expect(dependencies.callClaudeJSON).not.toHaveBeenCalled();
  });

  it("止める切り替えが入っていると、回数を予約せず Claude も呼ばずに limitReached を返す", async () => {
    const dependencies = createTestAICallDependencies({ inMaintenance: true });
    await expect(analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies })).resolves.toEqual({
      status: "limitReached",
    });
    expect(dependencies.reserveAICall).not.toHaveBeenCalled();
    expect(dependencies.callClaudeJSON).not.toHaveBeenCalled();
  });

  it("Claude が答えなかった時は aborted を投げる", async () => {
    await expect(
      analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies: createTestAICallDependencies({ answer: null }) }),
    ).rejects.toMatchObject({
      code: "aborted",
    });
  });

  it("写真が無い・大きすぎる依頼は、回数を予約せずに invalid-argument を投げる", async () => {
    for (const data of [{}, { imageBase64: "" }, { imageBase64: "A".repeat(MAX_MEAL_PHOTO_BASE64_LENGTH + 1) }, null]) {
      const dependencies = createTestAICallDependencies();
      await expect(analyzeMealPhoto({ uid: "user-1", data, dependencies })).rejects.toMatchObject({ code: "invalid-argument" });
      expect(dependencies.reserveAICall).not.toHaveBeenCalled();
    }
  });
});
