import { describe, expect, it } from "vitest";

import { FOLLOW_CODE_LENGTH, createFollowCode, normalizeFollowCode } from "../../src/public_gut";

describe("createFollowCode", () => {
  it(`紛らわしい文字 (0・O・1・I・L) を含まない ${FOLLOW_CODE_LENGTH} 文字の英大文字と数字を返す`, () => {
    for (let index = 0; index < 200; index++) {
      expect(createFollowCode()).toMatch(/^[A-HJKMNP-Z2-9]{8}$/);
    }
  });
});

describe("normalizeFollowCode", () => {
  it("空白を除いて大文字にそろえる", () => {
    expect(normalizeFollowCode(" abcd efgh ")).toBe("ABCDEFGH");
  });

  it("作った ID はそのまま通る", () => {
    const followCode = createFollowCode();
    expect(normalizeFollowCode(followCode)).toBe(followCode);
  });

  it("自分で選ぶ ID として、英大文字と数字の 4〜12 文字は通る (乱数の ID に使わない 0・O・1・I・L も入れられる)。小文字は大文字にそろえる", () => {
    for (const [value, expected] of [
      ["ABCD", "ABCD"],
      ["ABCDEFGHJKMN", "ABCDEFGHJKMN"],
      ["kin0", "KIN0"],
      ["OLIVE1", "OLIVE1"],
      ["2026GUT", "2026GUT"],
    ]) {
      expect(normalizeFollowCode(value), value).toBe(expected);
    }
  });

  it("3 文字以下・13 文字以上・記号・かな・空白だけ・文字列でない入力は invalid-argument", () => {
    for (const value of ["ABC", "ABCDEFGHJKMNP", "ABCD-EFG", "ABCD_EFG", "ABCD.EFG", "きんぐらむ", "ＡＢＣＤ", "   ", "", 12345678, null]) {
      expect(() => normalizeFollowCode(value), String(value)).toThrow(expect.objectContaining({ code: "invalid-argument" }));
    }
  });
});
