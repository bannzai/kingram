import { describe, expect, it } from "vitest";

import { MAX_MEAL_PHOTO_BASE64_LENGTH, analyzeMealPhoto, keepKnownFoodIDs, mealPhotoClaudeRequest } from "../../src/meal_photo";
import { createTestAICallDependencies } from "../support/ai_call_dependencies";
import { TEST_MASTER } from "../support/master";

describe("keepKnownFoodIDs", () => {
  it("同梱の食材の一覧に無い ID を捨て、残りを答えの順で返す", () => {
    expect(
      keepKnownFoodIDs({ answer: { foodIDs: ["food:test:natto", "food:unknown:ramen", "food:test:burdock"] }, foods: TEST_MASTER.foods }),
    ).toEqual(["food:test:natto", "food:test:burdock"]);
  });

  it("同じ ID は 1 つにまとめる", () => {
    expect(keepKnownFoodIDs({ answer: { foodIDs: ["food:test:natto", "food:test:natto"] }, foods: TEST_MASTER.foods })).toEqual([
      "food:test:natto",
    ]);
  });

  it("形が違う答えは空にする", () => {
    expect(keepKnownFoodIDs({ answer: { foodIDs: "food:test:natto" }, foods: TEST_MASTER.foods })).toEqual([]);
    expect(keepKnownFoodIDs({ answer: null, foods: TEST_MASTER.foods })).toEqual([]);
    expect(keepKnownFoodIDs({ answer: { foodIDs: [1, null] }, foods: TEST_MASTER.foods })).toEqual([]);
  });
});

describe("mealPhotoClaudeRequest", () => {
  it("指示に、似た食材へ置き換えないことと、溶けて見えない食材を写っている食材として返すことを含める (DIRECTION.md の 2026-12-08 の決定)", () => {
    const { system } = mealPhotoClaudeRequest({ imageBase64: "AAAA", foods: TEST_MASTER.foods });
    expect(system).toContain("見た目の似た一覧の食材に置き換えて返さないでください");
    expect(system).toContain("写っている料理に必ず使われる食材は、写っている食材として返してください (例: みそ汁のみそ)");
    expect(system).toContain("推測でしか言えない食材は返さないでください");
  });

  it("答えの形で、食材の ID を同梱の一覧の ID だけに限る", () => {
    const request = mealPhotoClaudeRequest({ imageBase64: "AAAA", foods: TEST_MASTER.foods });
    expect(request.schema).toMatchObject({
      properties: { foodIDs: { items: { enum: ["food:test:burdock", "food:test:natto"] } } },
    });
    expect(request.content[0]).toMatchObject({ type: "image", source: { type: "base64", media_type: "image/jpeg", data: "AAAA" } });
  });
});

describe("analyzeMealPhoto", () => {
  it("Claude の答えから、一覧にある食材の ID だけを返す", async () => {
    const dependencies = createTestAICallDependencies({ answer: { foodIDs: ["food:test:burdock", "food:unknown:x"] } });
    await expect(analyzeMealPhoto({ uid: "user-1", data: { imageBase64: "AAAA" }, dependencies })).resolves.toEqual({
      status: "ok",
      foodIDs: ["food:test:burdock"],
    });
    expect(dependencies.reserveAICall).toHaveBeenCalledWith("user-1");
    expect(dependencies.callClaudeJSON).toHaveBeenCalledTimes(1);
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
