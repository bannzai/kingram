import { describe, expect, it } from "vitest";

import {
  GLOBAL_DAILY_AI_CALL_LIMIT,
  MONTHLY_BUDGET_USD,
  USER_DAILY_AI_CALL_LIMIT,
  WORST_CASE_USD_PER_CALL,
  aiDailyCountExpireDateTime,
  decideAICallReservation,
  jstDateString,
} from "../../src/ai_call_limit";

describe("月の費用の上限", () => {
  it("全体の 1 日の上限 × 31 日 × 1 回の最悪の費用が、月 10 USD 以下になる", () => {
    expect(GLOBAL_DAILY_AI_CALL_LIMIT * 31 * WORST_CASE_USD_PER_CALL).toBeLessThanOrEqual(MONTHLY_BUDGET_USD);
  });

  it("1 回の最悪の費用は、文 25,000 token・画像 4,784 token・出力 4,000 token の Claude Haiku 5.5 の値段", () => {
    // (25,000 + 4,784) × 0.10 / 1,000,000 + 4,000 × 0.50 / 1,000,000
    expect(WORST_CASE_USD_PER_CALL).toBeCloseTo(0.0049784, 7);
  });
});

describe("jstDateString", () => {
  it("UTC の 15:00 より前は同じ日、15:00 からは日本時間の次の日になる", () => {
    expect(jstDateString(new Date("2026-12-05T14:59:59Z"))).toBe("2026-12-05");
    expect(jstDateString(new Date("2026-12-05T15:00:00Z"))).toBe("2026-12-06");
  });
});

describe("aiDailyCountExpireDateTime", () => {
  it("日付の次の日の日本時間の 0 時 (UTC の 15:00) を返す", () => {
    expect(aiDailyCountExpireDateTime("2026-12-05").toISOString()).toBe("2026-12-05T15:00:00.000Z");
  });

  it("月末と年末の日付も、次の日の日本時間の 0 時になる", () => {
    expect(aiDailyCountExpireDateTime("2026-12-31").toISOString()).toBe("2026-12-31T15:00:00.000Z");
    expect(jstDateString(aiDailyCountExpireDateTime("2026-12-31"))).toBe("2027-01-01");
  });

  it("その日の最後の時刻はまだ期限の前で、期限の時刻からは次の日になる", () => {
    const expireDateTime = aiDailyCountExpireDateTime("2026-12-05");
    expect(jstDateString(new Date(expireDateTime.getTime() - 1))).toBe("2026-12-05");
    expect(jstDateString(expireDateTime)).toBe("2026-12-06");
  });
});

describe("decideAICallReservation", () => {
  it("その日の最初の呼び出しは、利用者 1 回・全体 +1 で予約できる", () => {
    expect(decideAICallReservation({ userDailyAICall: null, deletedUserCount: 0, globalCount: 5, date: "2026-12-05" })).toEqual({
      allowed: true,
      userCount: 1,
      globalCount: 6,
    });
  });

  it("利用者の回数が 1 人 1 日の上限に達していると断る", () => {
    expect(
      decideAICallReservation({
        userDailyAICall: { date: "2026-12-05", count: USER_DAILY_AI_CALL_LIMIT }, deletedUserCount: 0,
        globalCount: 0,
        date: "2026-12-05",
      }),
    ).toEqual({ allowed: false });
  });

  it("利用者の回数が上限の 1 つ手前なら予約できる", () => {
    expect(
      decideAICallReservation({
        userDailyAICall: { date: "2026-12-05", count: USER_DAILY_AI_CALL_LIMIT - 1 }, deletedUserCount: 0,
        globalCount: 0,
        date: "2026-12-05",
      }),
    ).toEqual({ allowed: true, userCount: USER_DAILY_AI_CALL_LIMIT, globalCount: 1 });
  });

  it("全体の回数が全体の 1 日の上限に達していると、利用者の回数が 0 でも断る", () => {
    expect(decideAICallReservation({ userDailyAICall: null, deletedUserCount: 0, globalCount: GLOBAL_DAILY_AI_CALL_LIMIT, date: "2026-12-05" })).toEqual({
      allowed: false,
    });
  });

  it("予約の日付より後の日の回数があると、その日の回数が 0 でも断る (次の日の回数を前の日の日付で上書きしない)", () => {
    expect(
      decideAICallReservation({
        userDailyAICall: { date: "2026-12-06", count: 1 }, deletedUserCount: 0,
        globalCount: 0,
        date: "2026-12-05",
      }),
    ).toEqual({ allowed: false });
  });

  it("同じ日の回数は、その回数から数える (後の日の回数として断らない)", () => {
    expect(
      decideAICallReservation({
        userDailyAICall: { date: "2026-12-05", count: 1 }, deletedUserCount: 0,
        globalCount: 1,
        date: "2026-12-05",
      }),
    ).toEqual({ allowed: true, userCount: 2, globalCount: 2 });
  });

  it("データを消す前のその日の回数が上限に達していると、消した後の回数が 0 でも断る", () => {
    expect(
      decideAICallReservation({ userDailyAICall: null, deletedUserCount: USER_DAILY_AI_CALL_LIMIT, globalCount: 0, date: "2026-12-05" }),
    ).toEqual({ allowed: false });
  });

  it("データを消す前のその日の回数が上限の 1 つ手前なら、そこから数えて予約できる", () => {
    expect(
      decideAICallReservation({ userDailyAICall: null, deletedUserCount: USER_DAILY_AI_CALL_LIMIT - 1, globalCount: 0, date: "2026-12-05" }),
    ).toEqual({ allowed: true, userCount: USER_DAILY_AI_CALL_LIMIT, globalCount: 1 });
  });

  it("前の日の回数は 0 回として数える", () => {
    expect(
      decideAICallReservation({
        userDailyAICall: { date: "2026-12-04", count: USER_DAILY_AI_CALL_LIMIT }, deletedUserCount: 0,
        globalCount: 0,
        date: "2026-12-05",
      }),
    ).toEqual({ allowed: true, userCount: 1, globalCount: 1 });
  });
});
