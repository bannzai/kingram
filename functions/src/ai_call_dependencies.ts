import type { CallClaudeJSON } from "./claude";
import type { MaintenanceState } from "./maintenance/maintenance-state";
import type { Master } from "./master";

/** Claude を呼ぶ処理 (写真の解析・投稿の生成) が外から受け取るもの。本番は index.ts が、単体テストは差し替えを渡す。 */
export interface AICallDependencies {
  /** メンテナンス中かを読む (maintenance/reader.ts の readMaintenanceState) */
  readMaintenanceState: () => Promise<MaintenanceState>;
  /** 呼び出し 1 回分を予約し、上限に達していれば false を返す (ai_call_limit.ts の reserveAICall) */
  reserveAICall: (uid: string) => Promise<boolean>;
  /** Claude を呼ぶ */
  callClaudeJSON: CallClaudeJSON;
  /** 同梱のデータ */
  master: Master;
  /** 今の時刻 */
  now: () => Date;
}

/** 1 人 1 日か全体の 1 日の呼び出しの上限に達していて、Claude を呼ばなかったことを表す答え。 */
export interface LimitReachedResult {
  /** 上限に達した */
  status: "limitReached";
}

/**
 * Claude を呼んでよいかを返す。メンテナンス中 (止める切り替えが入っている) なら予約せずに false、
 * そうでなければ 1 回分を予約し、上限に達していれば false を返す。
 * メンテナンス中も上限と同じ答え (limitReached) にするのは、アプリがどちらも「今日は AI を使えない」として同じ代わりの表示をするため (issue #29 の完了条件)
 */
export async function isAICallAvailable({ uid, dependencies }: { uid: string; dependencies: AICallDependencies }): Promise<boolean> {
  if ((await dependencies.readMaintenanceState()).maintenance) {
    return false;
  }
  return dependencies.reserveAICall(uid);
}
