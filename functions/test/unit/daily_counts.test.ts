import { describe, expect, it } from "vitest";

import { aiDailyCountExpireDateTime, jstDateString } from "../../src/daily_counts";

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
