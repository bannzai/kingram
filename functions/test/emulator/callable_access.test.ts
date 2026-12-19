import { deleteApp, initializeApp } from "firebase/app";
import { connectAuthEmulator, getAuth, signInAnonymously } from "firebase/auth";
import { afterAll, describe, expect, it } from "vitest";

import { ENFORCE_APP_CHECK } from "../../src/app_check";

// firebase emulators:exec (package.json の test:emulator) の中で実行する。
// Functions の Emulator に callable のプロトコル (POST の JSON `{ data }`) で呼び、ログインと App Check の確かめ方を確かめる。

const projectID = "demo-kingram";
const functionsBaseURL = `http://127.0.0.1:5001/${projectID}/asia-northeast1`;

// Functions の Emulator は App Check のトークンを検証せずに中身だけを読む (bannzai/snapmon の functions/test/emulator と同じ署名の無い JWT)
const fakeAppCheckToken = [
  Buffer.from(JSON.stringify({ alg: "none", typ: "JWT" })).toString("base64url"),
  Buffer.from(JSON.stringify({ sub: "1:000000000000:ios:emulator", aud: [`projects/${projectID}`] })).toString("base64url"),
  "",
].join(".");

const app = initializeApp({ projectId: projectID, apiKey: "demo-api-key" }, "callable-access-test");
const auth = getAuth(app);
connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });

afterAll(async () => {
  await deleteApp(app);
});

/** callable の `name` を呼び、HTTP の応答を返す。`idToken`・`appCheckToken` が null の時はその header を付けない */
async function callFunction({
  name,
  idToken,
  appCheckToken,
  data,
}: {
  name: string;
  idToken: string | null;
  appCheckToken: string | null;
  data: unknown;
}): Promise<Response> {
  return fetch(`${functionsBaseURL}/${name}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
      ...(appCheckToken ? { "X-Firebase-AppCheck": appCheckToken } : {}),
    },
    body: JSON.stringify({ data }),
  });
}

/** 全部の callable の名前 (src/index.ts の export) */
/**
 * 全部の callable を呼ぶテストの待つ上限 (ミリ秒)。60 秒: Functions の Emulator は関数ごとに最初の呼び出しで読み込みを始め、
 * CI の runner では 12 個の最初の呼び出しが vitest の既定の 5 秒を超えた (run 47508493270)
 */
const ALL_CALLABLES_TIMEOUT_MS = 60_000;

const callableNames = [
  "analyzeMealPhoto",
  "generateGutPosts",
  "submitGutPosts",
  "fetchMyPublicGut",
  "publishGut",
  "changeFollowCode",
  "unpublishGut",
  "noticeStool",
  "followGut",
  "unfollowGut",
  "blockGut",
  "reportGut",
  "fetchFollowingFeed",
  "fetchFollowingStoolNotices",
  "deleteMyData",
];

describe("callable の呼び出しの確かめ方", () => {
  it("App Check を強制している", () => {
    expect(ENFORCE_APP_CHECK).toBe(true);
  });

  it("App Check のトークンが無い呼び出しは、ログインしていても 401 で断る", async () => {
    const idToken = await (await signInAnonymously(auth)).user.getIdToken();
    for (const name of callableNames) {
      expect((await callFunction({ name, idToken, appCheckToken: null, data: {} })).status, name).toBe(401);
    }
  }, ALL_CALLABLES_TIMEOUT_MS);

  it("ログインしていない呼び出しは、App Check のトークンがあっても UNAUTHENTICATED で断る", async () => {
    for (const name of callableNames) {
      const response = await callFunction({ name, idToken: null, appCheckToken: fakeAppCheckToken, data: {} });
      expect(response.status, name).toBe(401);
      expect((await response.json()).error.status, name).toBe("UNAUTHENTICATED");
    }
  }, ALL_CALLABLES_TIMEOUT_MS);

  it("ログインして App Check のトークンもある呼び出しは本体まで届く (fetchMyPublicGut は公開していない答えを返す)", async () => {
    const response = await callFunction({
      name: "fetchMyPublicGut",
      idToken: await (await signInAnonymously(auth)).user.getIdToken(),
      appCheckToken: fakeAppCheckToken,
      data: {},
    });
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ result: { followCode: null } });
  });
});
