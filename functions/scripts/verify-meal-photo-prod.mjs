#!/usr/bin/env node
/**
 * 本番 (kingram-prod) の callable `analyzeMealPhoto` に見本の写真 (test/fixtures/meal-photos/) を送り、
 * Claude が返した食材が期待 (cases.json) と合うかを確かめる。全件が合格なら exit 0、1 件でも不合格なら exit 1、
 * 確かめる途中で失敗したら exit 2。
 *
 * アプリと同じ経路 (匿名ログイン・App Check・callable) を通すため、App Check の debug token を実行の間だけ登録し、
 * 終わったら消す。写真ごとに匿名の利用者を作り、終わったら消す。
 *
 * 前提: macOS (plist を plutil で読む)、gcloud が kingram-prod の App Check を書ける利用者でログイン済み、
 * Kingram/GoogleService-Info.plist (gitignore 済み) がある。
 * 費用: 写真 1 枚ごとに Claude を 1 回呼び、全体の 1 日の上限 (src/ai_call_limit.ts) に数えられる。
 *
 * 使い方: node functions/scripts/verify-meal-photo-prod.mjs [--only <写真のファイル名>]...
 */
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { judgeMealPhotoResult, parseOnlyPhotoArguments, selectMealPhotoCases } from "./meal-photo-eval.mjs";

const functionsDirectory = join(dirname(fileURLToPath(import.meta.url)), "..");
const fixturesDirectory = join(functionsDirectory, "test", "fixtures", "meal-photos");
const plistPath = join(functionsDirectory, "..", "Kingram", "GoogleService-Info.plist");
// 確かめる先は本番だけにする (dev のプロジェクトは無い。ADR 0003)。別のプロジェクトの plist を取り違えた時に止めるため。
const expectedProjectID = "kingram-prod";

/** Kingram/GoogleService-Info.plist から API キー・アプリの ID・bundle ID・プロジェクトの ID を返す。kingram-prod 以外の plist なら throw する */
function readFirebaseConfig() {
  const config = JSON.parse(execFileSync("plutil", ["-convert", "json", "-o", "-", plistPath], { encoding: "utf8" }));
  if (config.PROJECT_ID !== expectedProjectID) {
    throw new Error(`${plistPath} の PROJECT_ID が ${expectedProjectID} ではない: ${config.PROJECT_ID}`);
  }
  return { apiKey: config.API_KEY, appID: config.GOOGLE_APP_ID, bundleID: config.BUNDLE_ID, projectID: config.PROJECT_ID };
}

/** fetch して答えの JSON を返す (本文が空なら {})。2xx 以外なら、label と状態と本文の先頭を付けて throw する */
async function requestJSON(url, init, label) {
  const response = await fetch(url, init);
  const text = await response.text();
  if (!response.ok) {
    // 本文の先頭 500 文字: Google の API のエラーの JSON (code・message・status) が収まり、HTML の答えでも端末を埋めない長さ
    throw new Error(`${label} が ${response.status} で失敗: ${text.slice(0, 500)}`);
  }
  return text.length === 0 ? {} : JSON.parse(text);
}

/** gcloud でログイン中の利用者として App Check の管理の API を呼ぶ時のヘッダーを返す */
function appCheckAdminHeaders(projectID) {
  return {
    Authorization: `Bearer ${execFileSync("gcloud", ["auth", "print-access-token"], { encoding: "utf8" }).trim()}`,
    "x-goog-user-project": projectID,
    "Content-Type": "application/json",
  };
}

/** 本番に出ている callable の関数の名前から、その URL への対応を返す (地域の値をこのスクリプトに写さないため、実体から読む) */
function readDeployedCallableURLs(projectID) {
  return new Map(
    execFileSync("gcloud", ["functions", "list", "--project", projectID, "--format=value(name,url)"], { encoding: "utf8" })
      .trim()
      .split("\n")
      .map((line) => line.split("\t")),
  );
}

/** 見本の写真をすべて (--only があればその写真だけ) 本番に送り、合否で process.exitCode を決める */
async function main() {
  const cases = selectMealPhotoCases(
    JSON.parse(readFileSync(join(fixturesDirectory, "cases.json"), "utf8")),
    parseOnlyPhotoArguments(process.argv.slice(2)),
  );
  const { apiKey, appID, bundleID, projectID } = readFirebaseConfig();
  const callableURLs = readDeployedCallableURLs(projectID);
  const apiKeyHeaders = { "Content-Type": "application/json", "X-Ios-Bundle-Identifier": bundleID };
  const appCheckApp = `https://firebaseappcheck.googleapis.com/v1/projects/${projectID}/apps/${appID}`;

  const debugToken = randomUUID();
  const debugTokenResource = await requestJSON(
    `${appCheckApp}/debugTokens`,
    {
      method: "POST",
      headers: appCheckAdminHeaders(projectID),
      body: JSON.stringify({ displayName: `verify-meal-photo-prod ${new Date().toISOString()}`, token: debugToken }),
    },
    "App Check の debug token の登録",
  );
  try {
    const { token: appCheckToken } = await requestJSON(
      `${appCheckApp}:exchangeDebugToken?key=${apiKey}`,
      { method: "POST", headers: apiKeyHeaders, body: JSON.stringify({ debugToken }) },
      "App Check の debug token の交換",
    );
    const outcomes = [];
    for (const testCase of cases) {
      outcomes.push(await analyzeAsNewAnonymousUser({ testCase, apiKey, apiKeyHeaders, appCheckToken, callableURLs }));
    }
    const passedCount = outcomes.filter((outcome) => outcome.passed).length;
    console.log(`PASSED=${passedCount} TOTAL=${cases.length}`);
    process.exitCode = passedCount === cases.length ? 0 : 1;
  } finally {
    // 削除の失敗で try の中の元のエラーを上書きしないため、削除の失敗は出力して exit 2 にするだけにする
    await requestJSON(
      `https://firebaseappcheck.googleapis.com/v1/${debugTokenResource.name}`,
      { method: "DELETE", headers: appCheckAdminHeaders(projectID) },
      `App Check の debug token (${debugTokenResource.name}) の削除`,
    ).catch((deleteError) => {
      console.error(deleteError instanceof Error ? deleteError.message : deleteError);
      process.exitCode = 2;
    });
  }
}

/**
 * 見本の写真 1 件を、新しく作った匿名の利用者として analyzeMealPhoto に送り、答えの合否を標準出力に 1 行の JSON で出して返す。
 * 写真ごとに利用者を分けるのは、1 人 1 日の呼び出しの上限 (src/ai_call_limit.ts) に見本の数が左右されないようにするため。
 * 作った利用者は、終わったら deleteMyData と Auth の削除で消す。
 */
async function analyzeAsNewAnonymousUser({ testCase, apiKey, apiKeyHeaders, appCheckToken, callableURLs }) {
  const { idToken, localId: anonymousUID } = await requestJSON(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${apiKey}`,
    { method: "POST", headers: apiKeyHeaders, body: JSON.stringify({ returnSecureToken: true }) },
    "匿名ログイン",
  );
  /** 作った匿名の利用者として callable の関数 callableName を callableData の入力で呼び、答えの JSON ({ result }) を返す */
  const callCallable = (callableName, callableData) => {
    if (!callableURLs.has(callableName)) {
      throw new Error(`本番に callable ${callableName} が無い`);
    }
    return requestJSON(
      callableURLs.get(callableName),
      {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${idToken}`, "X-Firebase-AppCheck": appCheckToken },
        body: JSON.stringify({ data: callableData }),
      },
      `callable ${callableName}`,
    );
  };
  try {
    const startedAt = Date.now();
    const { result } = await callCallable("analyzeMealPhoto", {
      imageBase64: readFileSync(join(fixturesDirectory, testCase.photo)).toString("base64"),
    });
    const judgement = judgeMealPhotoResult(testCase, result);
    console.log(
      JSON.stringify({ photo: testCase.photo, passed: judgement.passed, returned: result?.foodIDs ?? null, missing: judgement.missing, unexpected: judgement.unexpected, reason: judgement.reason, milliseconds: Date.now() - startedAt }),
    );
    return judgement;
  } finally {
    try {
      await callCallable("deleteMyData", {});
    } finally {
      await requestJSON(
        `https://identitytoolkit.googleapis.com/v1/accounts:delete?key=${apiKey}`,
        { method: "POST", headers: apiKeyHeaders, body: JSON.stringify({ idToken }) },
        `匿名の利用者 (uid ${anonymousUID}) の削除`,
      );
    }
  }
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : error);
  process.exitCode = 2;
});
