import * as crypto from "node:crypto";

import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { FOLLOW_CODE_LENGTH, publishGut } from "../../src/public_gut";

// firebase emulators:exec (package.json の test:emulator) の中で実行する (FIRESTORE_EMULATOR_HOST が入る)。
// 公開した時に乱数で作るフォローの ID が、ほかの人の今の ID か前の ID と重なった時に作り直すことを確かめる。
// 乱数を決めるため node:crypto の randomInt を差し替える。ほかのテストの乱数に効かないよう、ファイルを分けている。

vi.mock("node:crypto", async (importOriginal) => ({ ...(await importOriginal<typeof import("node:crypto")>()), randomInt: vi.fn() }));

const app = getApps()[0] ?? initializeApp({ projectId: "demo-kingram" });
const firestore = getFirestore(app);
const now = new Date("2026-12-05T12:00:00Z");

/** 乱数の最初の 1 回の ID (FOLLOW_CODE_CHARACTERS の先頭の文字を FOLLOW_CODE_LENGTH 個並べたもの) */
const firstAttemptFollowCode = "A".repeat(FOLLOW_CODE_LENGTH);

/** Firestore の Emulator のデータを全部消す */
async function clearFirestore(): Promise<void> {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/demo-kingram/databases/(default)/documents`, {
    method: "DELETE",
  });
}

beforeEach(async () => {
  await clearFirestore();
  // 最初の 1 回の ID の文字は全部 0 番目 (A) にし、その後は本物の乱数に戻す
  let calls = 0;
  vi.mocked(crypto.randomInt).mockImplementation(((max: number) => (calls++ < FOLLOW_CODE_LENGTH ? 0 : Math.floor(Math.random() * max))) as typeof crypto.randomInt);
});

afterEach(() => {
  vi.mocked(crypto.randomInt).mockReset();
});

describe("公開した時のフォローの ID", () => {
  it("乱数の ID がほかの人の前の ID と重なった時は、作り直した別の ID で公開する", async () => {
    await firestore.collection("publicGuts").doc("other").set({ id: "other", followCode: "OTHER234", followCodes: [firstAttemptFollowCode, "OTHER234"] });

    const { followCode } = await publishGut({ firestore, uid: "me", now });

    expect(followCode).not.toBe(firstAttemptFollowCode);
    expect((await firestore.collection("publicGuts").doc("me").get()).get("followCodes")).toEqual([followCode]);
  });

  it("乱数の ID がほかの人の今の ID と重なった時は、作り直した別の ID で公開する", async () => {
    await firestore.collection("publicGuts").doc("other").set({ id: "other", followCode: firstAttemptFollowCode, followCodes: [firstAttemptFollowCode] });

    const { followCode } = await publishGut({ firestore, uid: "me", now });

    expect(followCode).not.toBe(firstAttemptFollowCode);
  });

  it("ほかの人と重ならない時は、最初の乱数の ID で公開する", async () => {
    const { followCode } = await publishGut({ firestore, uid: "me", now });

    expect(followCode).toBe(firstAttemptFollowCode);
  });
});
