/**
 * 写真の解析の答え 1 件を、見本の写真の期待 (test/fixtures/meal-photos/cases.json の 1 件) と照らして合否を決める。
 * 合格は、答えが ok で、mustInclude の食材をすべて含み、mustInclude と mayInclude のどちらにも無い食材を含まない時だけ。
 *
 * @param {{ mustInclude: string[]; mayInclude: string[] }} expectation 見本の写真の期待
 * @param {unknown} result callable `analyzeMealPhoto` の答え (`{ status, foodIDs }`)
 * @returns {{ passed: boolean; missing: string[]; unexpected: string[]; reason?: string }}
 */
export function judgeMealPhotoResult(expectation, result) {
  const foodIDs = /** @type {{ foodIDs?: unknown } | null} */ (result)?.foodIDs;
  if (/** @type {{ status?: unknown } | null} */ (result)?.status !== "ok" || !Array.isArray(foodIDs)) {
    return { passed: false, missing: [...expectation.mustInclude], unexpected: [], reason: `status が ok ではない: ${JSON.stringify(result)}` };
  }
  const returned = new Set(foodIDs);
  const allowed = new Set([...expectation.mustInclude, ...expectation.mayInclude]);
  const missing = expectation.mustInclude.filter((foodID) => !returned.has(foodID));
  const unexpected = [...returned].filter((foodID) => !allowed.has(foodID));
  return { passed: missing.length === 0 && unexpected.length === 0, missing, unexpected };
}

/**
 * 見本の写真の期待の並び (cases.json) から、`--only` で名指しした写真だけを返す。名指しが無ければ全件を返す。
 * 名指しに cases.json に無い写真がある時は throw する (綴り違いで 0 件のまま全件合格と同じ結果にしないため)。
 *
 * @template {{ photo: string }} MealPhotoCase
 * @param {MealPhotoCase[]} allCases cases.json の全件
 * @param {string[]} onlyPhotos `--only` で名指しした写真のファイル名
 * @returns {MealPhotoCase[]}
 */
export function selectMealPhotoCases(allCases, onlyPhotos) {
  const unknownPhotos = onlyPhotos.filter((photo) => !allCases.some((testCase) => testCase.photo === photo));
  if (unknownPhotos.length > 0) {
    throw new Error(`--only に cases.json に無い写真がある: ${unknownPhotos.join(", ")}`);
  }
  return allCases.filter((testCase) => onlyPhotos.length === 0 || onlyPhotos.includes(testCase.photo));
}
