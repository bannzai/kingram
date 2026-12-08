import { readFileSync } from "node:fs";
import { join } from "node:path";

import { describe, expect, it } from "vitest";

import { loadMaster } from "../../src/master";
// @ts-expect-error: scripts/ の .mjs は型の宣言を持たない (vitest は .mjs をそのまま読む)
import { judgeMealPhotoResult, parseOnlyPhotoArguments, selectMealPhotoCases } from "../../scripts/meal-photo-eval.mjs";

const miso = "food:mext-8-2023:17045";
const wakame = "food:mext-8-2023:09041";
const spinach = "food:mext-8-2023:06267";
const apple = "food:mext-8-2023:07148";
const expectation = { mustInclude: [miso, wakame], mayInclude: [spinach] };

describe("judgeMealPhotoResult", () => {
  it("mustInclude をすべて含み、mayInclude の食材が混ざっても合格にする", () => {
    expect(judgeMealPhotoResult(expectation, { status: "ok", foodIDs: [wakame, spinach, miso] })).toEqual({
      passed: true,
      missing: [],
      unexpected: [],
    });
  });

  it("mustInclude の食材が 1 つでも欠けたら、欠けた食材を挙げて不合格にする", () => {
    expect(judgeMealPhotoResult(expectation, { status: "ok", foodIDs: [wakame] })).toEqual({
      passed: false,
      missing: [miso],
      unexpected: [],
    });
  });

  it("mustInclude にも mayInclude にも無い食材を返したら、その食材を挙げて不合格にする", () => {
    expect(judgeMealPhotoResult(expectation, { status: "ok", foodIDs: [miso, wakame, apple] })).toEqual({
      passed: false,
      missing: [],
      unexpected: [apple],
    });
  });

  it("食べ物が無い写真 (mustInclude が空) は、空の答えだけを合格にする", () => {
    const noFood = { mustInclude: [], mayInclude: [] };
    expect(judgeMealPhotoResult(noFood, { status: "ok", foodIDs: [] }).passed).toBe(true);
    expect(judgeMealPhotoResult(noFood, { status: "ok", foodIDs: [apple] })).toEqual({ passed: false, missing: [], unexpected: [apple] });
  });

  it("上限に達した答えと形の違う答えは、理由を付けて不合格にする", () => {
    const limitReached = judgeMealPhotoResult(expectation, { status: "limitReached" });
    expect(limitReached.passed).toBe(false);
    expect(limitReached.missing).toEqual([miso, wakame]);
    expect(limitReached.reason).toContain("limitReached");
    expect(judgeMealPhotoResult(expectation, { status: "limitReached", foodIDs: [miso, wakame] }).passed).toBe(false);
    expect(judgeMealPhotoResult(expectation, null).passed).toBe(false);
    expect(judgeMealPhotoResult(expectation, { status: "ok", foodIDs: "miso" }).passed).toBe(false);
  });
});

describe("parseOnlyPhotoArguments", () => {
  it("--only の後の写真のファイル名を順に返し、--only が無ければ空を返す", () => {
    expect(parseOnlyPhotoArguments(["--only", "cat.jpg", "--only", "miso-soup.jpg"])).toEqual(["cat.jpg", "miso-soup.jpg"]);
    expect(parseOnlyPhotoArguments([])).toEqual([]);
  });

  it("値の無い --only (末尾、続けて -- で始まる引数) は throw する (0 件で全件を本番に送らない)", () => {
    expect(() => parseOnlyPhotoArguments(["--only"])).toThrow("--only の後に写真のファイル名が無い");
    expect(() => parseOnlyPhotoArguments(["--only", "cat.jpg", "--only"])).toThrow("--only の後に写真のファイル名が無い");
    expect(() => parseOnlyPhotoArguments(["--only", "--only", "cat.jpg"])).toThrow("--only の後に写真のファイル名が無い");
  });

  it("--only <値> の形でない引数 (--only=値・打ち間違い・余った値) は、その引数を挙げて throw する", () => {
    expect(() => parseOnlyPhotoArguments(["--only=cat.jpg"])).toThrow("--only <写真のファイル名> の形でない引数がある: --only=cat.jpg");
    expect(() => parseOnlyPhotoArguments(["--onyl", "cat.jpg"])).toThrow("--only <写真のファイル名> の形でない引数がある: --onyl");
    expect(() => parseOnlyPhotoArguments(["--only", "cat.jpg", "miso-soup.jpg"])).toThrow(
      "--only <写真のファイル名> の形でない引数がある: miso-soup.jpg",
    );
  });
});

describe("selectMealPhotoCases", () => {
  const allCases = [{ photo: "miso-soup.jpg" }, { photo: "cat.jpg" }, { photo: "natto-spaghetti.jpg" }];

  it("名指しが無ければ全件を返す", () => {
    expect(selectMealPhotoCases(allCases, [])).toEqual(allCases);
  });

  it("名指しした写真だけを cases.json の順で返す", () => {
    expect(selectMealPhotoCases(allCases, ["natto-spaghetti.jpg", "miso-soup.jpg"])).toEqual([
      { photo: "miso-soup.jpg" },
      { photo: "natto-spaghetti.jpg" },
    ]);
  });

  it("名指しに cases.json に無い写真が 1 つでもあれば、その名前を挙げて throw する (0 件で全件合格にしない)", () => {
    expect(() => selectMealPhotoCases(allCases, ["miso-soup.jpg", "miso_soup.jpg"])).toThrow("--only に cases.json に無い写真がある: miso_soup.jpg");
    expect(() => selectMealPhotoCases(allCases, ["no-such.jpg"])).toThrow("no-such.jpg");
  });
});

describe("見本の写真の期待 (test/fixtures/meal-photos/cases.json)", () => {
  const fixturesDirectory = join(__dirname, "..", "fixtures", "meal-photos");
  const cases = JSON.parse(readFileSync(join(fixturesDirectory, "cases.json"), "utf8")) as {
    photo: string;
    mustInclude: string[];
    mayInclude: string[];
  }[];

  it("期待の食材の ID はすべて同梱の食材の一覧にあり、写真のファイルがある", () => {
    const knownFoodIDs = new Set(loadMaster().foods.map((food) => food.id));
    for (const testCase of cases) {
      expect([...testCase.mustInclude, ...testCase.mayInclude].filter((foodID) => !knownFoodIDs.has(foodID))).toEqual([]);
      expect(readFileSync(join(fixturesDirectory, testCase.photo)).subarray(0, 2)).toEqual(Buffer.from([0xff, 0xd8]));
    }
  });
});
