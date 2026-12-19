import { readFileSync } from "node:fs";

import { describe, expect, it } from "vitest";

import { NOT_IN_MAINTENANCE } from "../../src/maintenance/maintenance-state";
import { refuseSNSCallableInMaintenance, SNS_CALLABLES_REFUSED_IN_MAINTENANCE } from "../../src/sns_maintenance";

/** メンテナンス中の状態を返す読み手 */
const inMaintenance = async () => ({ ...NOT_IN_MAINTENANCE, maintenance: true });

/** メンテナンス中でない状態を返す読み手 */
const notInMaintenance = async () => NOT_IN_MAINTENANCE;

/** owner の答え (issue #154) でメンテナンス中に断る SNS の callable */
const refusedNames = [
  "submitGutPosts",
  "publishGut",
  "changeFollowCode",
  "noticeStool",
  "followGut",
  "reportGut",
  "fetchFollowingFeed",
];

/**
 * メンテナンス中にも通す SNS の callable (データの全削除・公開の停止・フォローの解除・ブロックと、公開の停止の画面が読む自分の公開の状態と、
 * フォローの解除の画面が読むフォローの ID の一覧。一覧の callable はメンテナンス中は知らせを返さない)
 */
const passedNames = ["deleteMyData", "unpublishGut", "unfollowGut", "blockGut", "fetchMyPublicGut", "fetchFollowingStoolNotices"];

describe("SNS の callable のメンテナンス中の扱い (issue #154)", () => {
  it("断る callable は、メンテナンス中に unavailable で断り、メンテナンス中でなければ通す", async () => {
    for (const name of refusedNames) {
      await expect(refuseSNSCallableInMaintenance({ name, readMaintenanceState: inMaintenance }), name).rejects.toMatchObject({ code: "unavailable" });
      await expect(refuseSNSCallableInMaintenance({ name, readMaintenanceState: notInMaintenance }), name).resolves.toBeUndefined();
    }
  });

  it("データの全削除・公開の停止・フォローの解除・ブロック・自分の公開の状態・フォローの ID の一覧は、メンテナンス中にも通す", async () => {
    for (const name of passedNames) {
      await expect(refuseSNSCallableInMaintenance({ name, readMaintenanceState: inMaintenance }), name).resolves.toBeUndefined();
    }
  });

  it("断る callable の一覧は、上の断る callable と同じ", () => {
    expect([...SNS_CALLABLES_REFUSED_IN_MAINTENANCE].sort()).toEqual([...refusedNames].sort());
  });

  it("src/index.ts の SNS の callable は、export の名前と同じ名前で snsCallable から作る (名前を取り違えると、断る callable を通してしまうため)", () => {
    const source = readFileSync(new URL("../../src/index.ts", import.meta.url), "utf8");
    const declarations = [...source.matchAll(/export const (\w+) = snsCallable\("(\w+)"/g)].map(([, exportName, name]) => ({ exportName, name }));
    expect(declarations.filter(({ exportName, name }) => exportName !== name)).toEqual([]);
    expect(declarations.map(({ name }) => name).sort()).toEqual([...refusedNames, ...passedNames].sort());
  });
});
