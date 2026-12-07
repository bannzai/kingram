/**
 * 写真の解析の答え 1 件を、見本の写真の期待 (test/fixtures/meal-photos/cases.json の 1 件) と照らして合否を決める。
 * 合格は、答えが ok で、mustInclude の食材をすべて含み、mustInclude と mayInclude のどちらにも無い食材を含まない時だけ。
 *
 * @param {{ mustInclude: string[]; mayInclude: string[] }} expectation 見本の写真の期待
 * @param {unknown} result callable `analyzeMealPhoto` の答え (`{ status, foodIDs }`)
 * @returns {{ passed: boolean; missing: string[]; unexpected: string[]; reason?: string }}
 */
export function judgeMealPhotoResult(expectation, result) {
  const status = /** @type {{ status?: unknown } | null} */ (result)?.status;
  const foodIDs = /** @type {{ foodIDs?: unknown } | null} */ (result)?.foodIDs;
  if (status !== "ok" || !Array.isArray(foodIDs)) {
    return { passed: false, missing: [...expectation.mustInclude], unexpected: [], reason: `status が ok ではない: ${JSON.stringify(result)}` };
  }
  const returned = new Set(foodIDs);
  const allowed = new Set([...expectation.mustInclude, ...expectation.mayInclude]);
  const missing = expectation.mustInclude.filter((foodID) => !returned.has(foodID));
  const unexpected = [...returned].filter((foodID) => !allowed.has(foodID));
  return { passed: missing.length === 0 && unexpected.length === 0, missing, unexpected };
}
