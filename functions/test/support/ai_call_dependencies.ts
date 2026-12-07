import { vi } from "vitest";

import type { AICallDependencies } from "../../src/ai_call_dependencies";
import { NOT_IN_MAINTENANCE } from "../../src/maintenance/maintenance-state";
import { TEST_MASTER } from "./master";

/**
 * 単体テストで使う AICallDependencies を返す。既定はメンテナンス中でなく、予約は通り、Claude は `answer` を返す。
 * 引数で一部を差し替えられる。Claude と予約の呼び出しは vi.fn で数えられる。
 */
export function createTestAICallDependencies({
  inMaintenance = false,
  reserveResult = true,
  answer = null,
}: {
  inMaintenance?: boolean;
  reserveResult?: boolean;
  answer?: unknown;
} = {}) {
  return {
    readMaintenanceState: vi.fn(async () => ({ ...NOT_IN_MAINTENANCE, maintenance: inMaintenance })),
    reserveAICall: vi.fn(async () => reserveResult),
    callClaudeJSON: vi.fn(async () => answer),
    master: TEST_MASTER,
    // 2026-12-05T12:00:00Z: テストの結果の日時を決まった値にするため
    now: () => new Date("2026-12-05T12:00:00Z"),
  } satisfies AICallDependencies;
}
