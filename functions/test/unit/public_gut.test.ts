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

  it("長さが違う・使わない文字を含む・文字列でない入力は invalid-argument", () => {
    for (const value of ["ABCDEFG", "ABCDEFGHJ", "ABCDEFG0", "ABCDEFGO", "ABCDEFG1", "ABCDEFGI", "ABCDEFGL", "ABCD-EFG", 12345678, null]) {
      expect(() => normalizeFollowCode(value), String(value)).toThrow(expect.objectContaining({ code: "invalid-argument" }));
    }
  });
});
