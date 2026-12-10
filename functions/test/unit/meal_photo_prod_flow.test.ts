import { describe, expect, it, vi } from "vitest";

// @ts-expect-error: scripts/ の .mjs は型の宣言を持たない (vitest は .mjs をそのまま読む)
import { analyzeAsNewAnonymousUser, runMealPhotoVerification } from "../../scripts/meal-photo-prod-flow.mjs";

const miso = "food:mext-8-2023:17045";
const wakame = "food:mext-8-2023:09041";
const misoSoup = { photo: "miso-soup.jpg", mustInclude: [miso, wakame], mayInclude: [] };
const cat = { photo: "cat.jpg", mustInclude: [], mayInclude: [] };

/** runMealPhotoVerification に渡す、本番の API の代わり。呼ばれた順を calls に積む */
function verificationDependencies(overrides: Record<string, unknown> = {}) {
  const calls: string[] = [];
  const errors: string[] = [];
  const logs: string[] = [];
  const dependencies = {
    cases: [misoSoup, cat],
    registerDebugToken: vi.fn(async () => {
      calls.push("register");
      return { debugToken: "debug-token", name: "projects/p/apps/a/debugTokens/1" };
    }),
    exchangeDebugToken: vi.fn(async () => {
      calls.push("exchange");
      return "app-check-token";
    }),
    analyzeCase: vi.fn(async (testCase: { photo: string }) => {
      calls.push(`analyze ${testCase.photo}`);
      return { passed: true };
    }),
    deleteDebugToken: vi.fn(async () => {
      calls.push("deleteDebugToken");
    }),
    log: (line: string) => logs.push(line),
    logError: (line: string) => errors.push(line),
    ...overrides,
  };
  return { dependencies, calls, errors, logs };
}

describe("runMealPhotoVerification", () => {
  it("全件が合格なら 0 を返し、合格の数を出して debug token を消す", async () => {
    const { dependencies, calls, errors, logs } = verificationDependencies();

    expect(await runMealPhotoVerification(dependencies)).toBe(0);
    expect(calls).toEqual(["register", "exchange", "analyze miso-soup.jpg", "analyze cat.jpg", "deleteDebugToken"]);
    expect(logs).toEqual(["PASSED=2 TOTAL=2"]);
    expect(errors).toEqual([]);
  });

  it("1 件でも不合格なら、残りの写真も確かめてから 1 を返す", async () => {
    const { dependencies, calls } = verificationDependencies({
      analyzeCase: vi.fn(async (testCase: { photo: string }) => ({ passed: testCase.photo !== "miso-soup.jpg" })),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(1);
    expect(dependencies.analyzeCase).toHaveBeenCalledTimes(2);
    expect(calls).toContain("deleteDebugToken");
  });

  it("写真の確かめが途中で失敗したら、残りを送らずに debug token を消して 2 を返し、エラーを出す", async () => {
    const { dependencies, calls, errors } = verificationDependencies({
      analyzeCase: vi.fn(async () => {
        calls.push("analyze");
        throw new Error("callable analyzeMealPhoto が 500 で失敗");
      }),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(2);
    expect(calls).toEqual(["register", "exchange", "analyze", "deleteDebugToken"]);
    expect(errors).toEqual(["callable analyzeMealPhoto が 500 で失敗"]);
  });

  it("debug token の交換に失敗しても、debug token を消して 2 を返す", async () => {
    const { dependencies, calls } = verificationDependencies({
      exchangeDebugToken: vi.fn(async () => {
        throw new Error("交換に失敗");
      }),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(2);
    expect(calls).toEqual(["register", "deleteDebugToken"]);
  });

  it("全件が合格でも、debug token の削除に失敗したら 2 を返し、削除のエラーを出す", async () => {
    const { dependencies, errors } = verificationDependencies({
      deleteDebugToken: vi.fn(async () => {
        throw new Error("debug token の削除が 403 で失敗");
      }),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(2);
    expect(errors).toEqual(["debug token の削除が 403 で失敗"]);
  });

  it("途中の失敗の後に debug token の削除も失敗したら、元のエラーを上書きせず両方を出して 2 を返す", async () => {
    const { dependencies, errors } = verificationDependencies({
      analyzeCase: vi.fn(async () => {
        throw new Error("元のエラー");
      }),
      deleteDebugToken: vi.fn(async () => {
        throw new Error("削除のエラー");
      }),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(2);
    expect(errors).toEqual(["削除のエラー", "元のエラー"]);
  });

  it("debug token の登録に失敗したら、写真を送らず削除も呼ばずに 2 を返す", async () => {
    const { dependencies, errors } = verificationDependencies({
      registerDebugToken: vi.fn(async () => {
        throw new Error("登録が 403 で失敗");
      }),
    });

    expect(await runMealPhotoVerification(dependencies)).toBe(2);
    expect(dependencies.analyzeCase).not.toHaveBeenCalled();
    expect(dependencies.deleteDebugToken).not.toHaveBeenCalled();
    expect(errors).toEqual(["登録が 403 で失敗"]);
  });
});

/** analyzeAsNewAnonymousUser に渡す、本番の API の代わり。呼ばれた順を calls に積む */
function anonymousUserDependencies(overrides: Record<string, unknown> = {}) {
  const calls: string[] = [];
  const errors: string[] = [];
  const logs: string[] = [];
  const user = { idToken: "id-token", uid: "uid-1" };
  const dependencies = {
    testCase: misoSoup,
    signUpAnonymously: vi.fn(async () => {
      calls.push("signUp");
      return user;
    }),
    callCallable: vi.fn(async (_user: unknown, callableName: string) => {
      calls.push(callableName);
      return callableName === "analyzeMealPhoto" ? { result: { status: "ok", foodIDs: [miso, wakame] } } : { result: {} };
    }),
    deleteAnonymousUser: vi.fn(async () => {
      calls.push("deleteAnonymousUser");
    }),
    readPhotoBase64: vi.fn((photo: string) => `base64 of ${photo}`),
    log: (line: string) => logs.push(line),
    logError: (line: string) => errors.push(line),
    ...overrides,
  };
  return { dependencies, calls, errors, logs, user };
}

describe("analyzeAsNewAnonymousUser", () => {
  it("作った利用者で写真を送って合否を返し、deleteMyData → Auth の削除の順で利用者を消す", async () => {
    const { dependencies, calls, logs, user } = anonymousUserDependencies();

    expect(await analyzeAsNewAnonymousUser(dependencies)).toEqual({ passed: true, missing: [], unexpected: [] });
    expect(calls).toEqual(["signUp", "analyzeMealPhoto", "deleteMyData", "deleteAnonymousUser"]);
    expect(dependencies.callCallable).toHaveBeenNthCalledWith(1, user, "analyzeMealPhoto", { imageBase64: "base64 of miso-soup.jpg" });
    expect(dependencies.deleteAnonymousUser).toHaveBeenCalledWith(user);
    expect(JSON.parse(logs[0])).toMatchObject({ photo: "miso-soup.jpg", passed: true, returned: [miso, wakame] });
  });

  it("写真の解析が失敗しても、deleteMyData → Auth の削除の順で利用者を消し、解析のエラーで reject する", async () => {
    const { dependencies, calls } = anonymousUserDependencies({
      callCallable: vi.fn(async (_user: unknown, callableName: string) => {
        calls.push(callableName);
        if (callableName === "analyzeMealPhoto") {
          throw new Error("callable analyzeMealPhoto が 500 で失敗");
        }
        return { result: {} };
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("callable analyzeMealPhoto が 500 で失敗");
    expect(calls).toEqual(["signUp", "analyzeMealPhoto", "deleteMyData", "deleteAnonymousUser"]);
  });

  it("deleteMyData が失敗しても Auth の削除まで行い、deleteMyData のエラーで reject する", async () => {
    const { dependencies, calls } = anonymousUserDependencies({
      callCallable: vi.fn(async (_user: unknown, callableName: string) => {
        calls.push(callableName);
        if (callableName === "deleteMyData") {
          throw new Error("callable deleteMyData が 500 で失敗");
        }
        return { result: { status: "ok", foodIDs: [miso, wakame] } };
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("callable deleteMyData が 500 で失敗");
    expect(calls).toEqual(["signUp", "analyzeMealPhoto", "deleteMyData", "deleteAnonymousUser"]);
  });

  it("Auth の削除が失敗したら、そのエラーで reject する (確かめ全体は 2 で終わる)", async () => {
    const { dependencies } = anonymousUserDependencies({
      deleteAnonymousUser: vi.fn(async () => {
        throw new Error("匿名の利用者 (uid uid-1) の削除が 400 で失敗");
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("匿名の利用者 (uid uid-1) の削除が 400 で失敗");
  });

  it("解析と deleteMyData と Auth の削除がすべて失敗したら、最初の解析のエラーで reject し、後の 2 つを出す", async () => {
    const { dependencies, calls, errors } = anonymousUserDependencies({
      callCallable: vi.fn(async (_user: unknown, callableName: string) => {
        calls.push(callableName);
        throw new Error(`callable ${callableName} が 500 で失敗`);
      }),
      deleteAnonymousUser: vi.fn(async () => {
        calls.push("deleteAnonymousUser");
        throw new Error("匿名の利用者 (uid uid-1) の削除が 400 で失敗");
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("callable analyzeMealPhoto が 500 で失敗");
    expect(calls).toEqual(["signUp", "analyzeMealPhoto", "deleteMyData", "deleteAnonymousUser"]);
    expect(errors).toEqual(["callable deleteMyData が 500 で失敗", "匿名の利用者 (uid uid-1) の削除が 400 で失敗"]);
  });

  it("deleteMyData と Auth の削除が両方失敗したら、deleteMyData のエラーで reject し、Auth の削除のエラーを出す", async () => {
    const { dependencies, errors } = anonymousUserDependencies({
      callCallable: vi.fn(async (_user: unknown, callableName: string) => {
        if (callableName === "deleteMyData") {
          throw new Error("callable deleteMyData が 500 で失敗");
        }
        return { result: { status: "ok", foodIDs: [miso, wakame] } };
      }),
      deleteAnonymousUser: vi.fn(async () => {
        throw new Error("匿名の利用者 (uid uid-1) の削除が 400 で失敗");
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("callable deleteMyData が 500 で失敗");
    expect(errors).toEqual(["匿名の利用者 (uid uid-1) の削除が 400 で失敗"]);
  });

  it("匿名ログインに失敗したら、写真を送らず削除も呼ばずに reject する", async () => {
    const { dependencies } = anonymousUserDependencies({
      signUpAnonymously: vi.fn(async () => {
        throw new Error("匿名ログインが 400 で失敗");
      }),
    });

    await expect(analyzeAsNewAnonymousUser(dependencies)).rejects.toThrow("匿名ログインが 400 で失敗");
    expect(dependencies.callCallable).not.toHaveBeenCalled();
    expect(dependencies.deleteAnonymousUser).not.toHaveBeenCalled();
  });
});
