import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from "@firebase/rules-unit-testing";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { Timestamp, collection, deleteDoc, doc, getDoc, getDocs, setDoc, updateDoc } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

// firebase emulators:exec (package.json の test:emulator) の中で実行する。
// firebase/firestore.rules が、owner が承認した型のコメントの読み書きの範囲 (issue #28・#30) を守ることを確かめる。

let testEnvironment: RulesTestEnvironment;

beforeAll(async () => {
  testEnvironment = await initializeTestEnvironment({
    projectId: "demo-kingram",
    firestore: { rules: readFileSync(join(__dirname, "..", "..", "..", "firebase", "firestore.rules"), "utf8") },
  });
});

afterAll(async () => {
  await testEnvironment.cleanup();
});

beforeEach(async () => {
  await testEnvironment.clearFirestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const firestore = context.firestore();
    await setDoc(doc(firestore, "users/alice"), { id: "alice", createdDateTime: Timestamp.now(), dailyAICall: { date: "2026-12-05", count: 1 } });
    await setDoc(doc(firestore, "users/alice/following/bob"), { id: "bob", followCode: "ABCDEFGH", followedDateTime: Timestamp.now() });
    await setDoc(doc(firestore, "users/alice/blocks/carol"), { id: "carol", blockedDateTime: Timestamp.now() });
    await setDoc(doc(firestore, "aiDailyCounts/2026-12-05"), { id: "2026-12-05", count: 1 });
    await setDoc(doc(firestore, "publicGuts/bob"), { id: "bob", followCode: "ABCDEFGH", publishedDateTime: Timestamp.now() });
    await setDoc(doc(firestore, "publicGuts/bob/posts/p1"), {
      id: "p1",
      authorName: "ビフィズス菌",
      authorBacteriumID: "bacterium:x",
      text: "やあ",
      postedDateTime: Timestamp.now(),
    });
    await setDoc(doc(firestore, "publicGuts/bob/stoolNotices/n1"), {
      id: "n1",
      departedCount: 3,
      noticedDateTime: Timestamp.now(),
      expireDateTime: Timestamp.now(),
    });
    await setDoc(doc(firestore, "reports/r0"), {
      id: "r0",
      reporterUID: "alice",
      reportedUID: "bob",
      reportedPostID: null,
      reportedDateTime: Timestamp.now(),
    });
  });
});

describe("User", () => {
  it("本人は自分の User を読める", async () => {
    await assertSucceeds(getDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "users/alice")));
  });

  it("ほかの利用者の User は読めない", async () => {
    await assertFails(getDoc(doc(testEnvironment.authenticatedContext("bob").firestore(), "users/alice")));
  });

  it("本人も User を書けない (AI の呼び出しの回数を書き換えられない)", async () => {
    await assertFails(
      setDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "users/alice"), {
        id: "alice",
        dailyAICall: { date: "2026-12-05", count: 0 },
      }),
    );
  });
});

describe("AIDailyCount", () => {
  it("利用者は読めない", async () => {
    await assertFails(getDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "aiDailyCounts/2026-12-05")));
  });

  it("利用者は書けない", async () => {
    await assertFails(setDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "aiDailyCounts/2026-12-05"), { id: "2026-12-05", count: 0 }));
  });
});

describe("PublicGut・PublicGutPost・StoolNotice", () => {
  for (const path of ["publicGuts/bob", "publicGuts/bob/posts/p1", "publicGuts/bob/stoolNotices/n1"]) {
    // 公開した人の uid (文書の ID と id) を、ほかの利用者に集めさせないため。アプリは callable で受け取る
    it(`${path}: ログインしていても、ほかの利用者は読めない`, async () => {
      await assertFails(getDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), path)));
    });

    it(`${path}: 本人 (bob) も直接は読めない`, async () => {
      await assertFails(getDoc(doc(testEnvironment.authenticatedContext("bob").firestore(), path)));
    });

    it(`${path}: ログインしていないと読めない`, async () => {
      await assertFails(getDoc(doc(testEnvironment.unauthenticatedContext().firestore(), path)));
    });

    it(`${path}: 本人 (bob) も書けない`, async () => {
      await assertFails(setDoc(doc(testEnvironment.authenticatedContext("bob").firestore(), path), { id: "x" }));
    });
  }

  it("本人 (bob) も、自分の公開の文書のフォローの ID を直接は書き換えられない (重なりの確かめは changeFollowCode だけが行う。issue #90)", async () => {
    await assertFails(updateDoc(doc(testEnvironment.authenticatedContext("bob").firestore(), "publicGuts/bob"), { followCode: "MYNAME" }));
  });

  it("publicGuts の一覧は、ログインしていても読めない", async () => {
    await assertFails(getDocs(collection(testEnvironment.authenticatedContext("alice").firestore(), "publicGuts")));
  });
});

describe("Following", () => {
  const following = () => ({ id: "bob", followCode: "ABCDEFGH", followedDateTime: Timestamp.now() });

  it("本人は読めて消せるが、作ることも書き換えることもできない (フォローできる人の数の上限を followGut だけが守るため。issue #154)", async () => {
    const firestore = testEnvironment.authenticatedContext("alice").firestore();
    await assertSucceeds(getDoc(doc(firestore, "users/alice/following/bob")));
    await assertFails(setDoc(doc(firestore, "users/alice/following/dave"), { ...following(), id: "dave" }));
    await assertFails(updateDoc(doc(firestore, "users/alice/following/bob"), { followedDateTime: Timestamp.now() }));
    await assertSucceeds(deleteDoc(doc(firestore, "users/alice/following/bob")));
  });

  it("ほかの利用者は読めない・書けない", async () => {
    const firestore = testEnvironment.authenticatedContext("bob").firestore();
    await assertFails(getDoc(doc(firestore, "users/alice/following/bob")));
    await assertFails(setDoc(doc(firestore, "users/alice/following/bob"), following()));
  });
});

describe("Block", () => {
  const block = () => ({ id: "carol", blockedDateTime: Timestamp.now() });

  it("本人は読めて、型のとおりなら書けて消せる", async () => {
    const firestore = testEnvironment.authenticatedContext("alice").firestore();
    await assertSucceeds(getDoc(doc(firestore, "users/alice/blocks/carol")));
    await assertSucceeds(setDoc(doc(firestore, "users/alice/blocks/carol"), block()));
    await assertSucceeds(deleteDoc(doc(firestore, "users/alice/blocks/carol")));
  });

  it("本人でも型に無い項目は書けない", async () => {
    await assertFails(setDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "users/alice/blocks/carol"), { ...block(), extra: 1 }));
  });

  it("ほかの利用者は読めない・書けない", async () => {
    const firestore = testEnvironment.authenticatedContext("bob").firestore();
    await assertFails(getDoc(doc(firestore, "users/alice/blocks/carol")));
    await assertFails(setDoc(doc(firestore, "users/alice/blocks/carol"), block()));
  });
});

describe("Report", () => {
  const report = (reporterUID: string) => ({
    id: "r1",
    reporterUID,
    reportedUID: "bob",
    reportedPostID: "p1",
    reportedDateTime: Timestamp.now(),
  });

  it("ログインした利用者も、自分の名前の通報を直接は作れない (通報は reportGut だけが書き、1 日の上限を通す。issue #154)", async () => {
    await assertFails(setDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "reports/r1"), report("alice")));
  });

  it("ほかの人の名前で通報を作れない", async () => {
    await assertFails(setDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "reports/r1"), report("carol")));
  });

  it("ログインしていないと作れない", async () => {
    await assertFails(setDoc(doc(testEnvironment.unauthenticatedContext().firestore(), "reports/r1"), report("alice")));
  });

  it("通報した本人も読めない", async () => {
    await assertFails(getDoc(doc(testEnvironment.authenticatedContext("alice").firestore(), "reports/r0")));
  });
});
