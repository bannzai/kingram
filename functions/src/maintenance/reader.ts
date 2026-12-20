// きんぐらむがメンテナンス中かを読む、Functions で 1 つだけの読み手。腸内SNS の関数が、動く前に読む (sns_maintenance.ts)。
// 状態の切り替えは owner が `service-maintenance on kingram` / `off kingram` で行う (castle の service-maintenance-setup skill)。

import { createMaintenanceReader } from "./maintenance-state";

/** きんぐらむの状態を返す URL (`<状態を返す Worker の URL>/<サービス名>`)。誰でも読める公開の URL。 */
export const KINGRAM_MAINTENANCE_STATE_URL = "https://service-maintenance.star-kojiki.workers.dev/kingram";

/**
 * 読んだ状態をインスタンスごとに一定の時間覚える読み手 (時間は maintenance-state.ts の createMaintenanceReader が決める)。
 * 関数ごとに作ると覚えた状態を使い回せないため、モジュールの先頭で 1 度だけ作る。
 */
export const readMaintenanceState = createMaintenanceReader({ stateURL: KINGRAM_MAINTENANCE_STATE_URL });
