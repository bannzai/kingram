import { judgeMealPhotoResult } from "./meal-photo-eval.mjs";

/**
 * 本番に見本の写真を送って確かめる流れ (verify-meal-photo-prod.mjs) のうち、終了コードの振り分けと後片付けの順。
 * 本番の API を呼ぶ処理は引数で受け取る (単体テストで差し替えるため)。
 */

/** throw された値を、標準エラーに出す 1 行にする */
function errorMessage(error) {
  return error instanceof Error ? error.message : String(error);
}

/**
 * App Check の debug token を登録し、交換した App Check のトークンで見本の写真を 1 件ずつ確かめ、最後に debug token を消して、
 * 終了コードを返す。全件が合格なら 0、1 件でも不合格なら 1、途中で失敗した時と debug token の削除に失敗した時は 2。
 * debug token の削除は、途中で失敗した時も行う。削除の失敗は、途中の失敗のエラーを上書きせず、両方を標準エラーに出す。
 * 登録に失敗した時は、消すものが無いため削除を呼ばない。
 *
 * @template Registration
 * @template {{ photo: string }} MealPhotoCase
 * @param {{
 *   cases: MealPhotoCase[];
 *   registerDebugToken: () => Promise<Registration>;
 *   exchangeDebugToken: (registration: Registration) => Promise<string>;
 *   analyzeCase: (testCase: MealPhotoCase, appCheckToken: string) => Promise<{ passed: boolean }>;
 *   deleteDebugToken: (registration: Registration) => Promise<unknown>;
 *   log: (line: string) => void;
 *   logError: (line: string) => void;
 * }} dependencies 確かめる見本と、本番の API を呼ぶ処理・出力先
 * @returns {Promise<0 | 1 | 2>}
 */
export async function runMealPhotoVerification({ cases, registerDebugToken, exchangeDebugToken, analyzeCase, deleteDebugToken, log, logError }) {
  /** @type {0 | 1 | 2} */
  let exitCode = 2;
  try {
    const registration = await registerDebugToken();
    try {
      const appCheckToken = await exchangeDebugToken(registration);
      const outcomes = [];
      for (const testCase of cases) {
        outcomes.push(await analyzeCase(testCase, appCheckToken));
      }
      const passedCount = outcomes.filter((outcome) => outcome.passed).length;
      log(`PASSED=${passedCount} TOTAL=${cases.length}`);
      exitCode = passedCount === cases.length ? 0 : 1;
    } finally {
      try {
        await deleteDebugToken(registration);
      } catch (deleteError) {
        logError(errorMessage(deleteError));
        exitCode = 2;
      }
    }
  } catch (error) {
    logError(errorMessage(error));
    return 2;
  }
  return exitCode;
}

/**
 * 見本の写真 1 件を、新しく作った匿名の利用者として analyzeMealPhoto に送り、答えの合否を log に 1 行の JSON で出して返す。
 * 作った利用者は、成否を問わず deleteMyData → Auth の削除の順で消す。deleteMyData が失敗しても Auth の削除は行う。
 * 解析か削除のどれかが失敗した時は、最初に起きた失敗のエラーで reject し、後から起きた失敗のエラーは logError に出す。
 *
 * @template User
 * @template {{ photo: string; mustInclude: string[]; mayInclude: string[] }} MealPhotoCase
 * @param {{
 *   testCase: MealPhotoCase;
 *   signUpAnonymously: () => Promise<User>;
 *   callCallable: (user: User, callableName: string, callableData: unknown) => Promise<{ result?: unknown }>;
 *   deleteAnonymousUser: (user: User) => Promise<unknown>;
 *   readPhotoBase64: (photo: string) => string;
 *   log: (line: string) => void;
 *   logError: (line: string) => void;
 * }} dependencies 確かめる見本と、本番の API を呼ぶ処理・出力先
 * @returns {Promise<{ passed: boolean; missing: string[]; unexpected: string[]; reason?: string }>}
 */
export async function analyzeAsNewAnonymousUser({ testCase, signUpAnonymously, callCallable, deleteAnonymousUser, readPhotoBase64, log, logError }) {
  const user = await signUpAnonymously();
  const errors = [];
  let judgement;
  try {
    const startedAt = Date.now();
    const { result } = await callCallable(user, "analyzeMealPhoto", { imageBase64: readPhotoBase64(testCase.photo) });
    judgement = judgeMealPhotoResult(testCase, result);
    log(
      JSON.stringify({
        photo: testCase.photo,
        passed: judgement.passed,
        returned: /** @type {{ foodIDs?: unknown } | null | undefined} */ (result)?.foodIDs ?? null,
        missing: judgement.missing,
        unexpected: judgement.unexpected,
        reason: judgement.reason,
        milliseconds: Date.now() - startedAt,
      }),
    );
  } catch (error) {
    errors.push(error);
  }
  try {
    await callCallable(user, "deleteMyData", {});
  } catch (error) {
    errors.push(error);
  }
  try {
    await deleteAnonymousUser(user);
  } catch (error) {
    errors.push(error);
  }
  if (errors.length > 0) {
    for (const laterError of errors.slice(1)) {
      logError(errorMessage(laterError));
    }
    throw errors[errors.length - 1];
  }
  return judgement;
}
