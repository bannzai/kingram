import { type DocumentSnapshot, FieldPath, FieldValue, type Firestore, Timestamp } from "firebase-admin/firestore";

// AI (Claude) の呼び出しの費用を月 10 USD 以下に抑えるための値と、呼び出しの回数の予約 (owner の決定: issue #21 の表の「月 10 USD」)。
// 値はすべて最悪の場合 (入力と出力が上限いっぱい) で計算する。計算は documents/adr/0003-firebase-server-for-ai.md と PR 本文にも書く。

/**
 * 使うモデル。owner が「上限の数と使うモデルは agent が月 10 USD に収まるように計算して決める」と委ねた (issue #28)。
 * 一番安い Claude Haiku 5.5 にした: 写真から一覧の食材を選ぶことと短い投稿を作ることは、深い推論の要らない仕事のため
 */
export const CLAUDE_MODEL = "claude-haiku-5-5";

/** 入力 1 token の値段 (USD)。https://platform.claude.com/docs/en/about-claude/pricing の Claude Haiku 5.5 の $0.10 / MTok (2026-12-05 に確認。入力が 10 万 token 以下の時の値段で、下の上限で必ず 10 万以下になる) */
export const INPUT_USD_PER_TOKEN = 0.1 / 1_000_000;

/** 出力 1 token の値段 (USD)。同じ価格表の Claude Haiku 5.5 の $0.50 / MTok。思考の token も出力として数えられる */
export const OUTPUT_USD_PER_TOKEN = 0.5 / 1_000_000;

/**
 * 1 回の呼び出しで送る文 (system と user の文) の UTF-8 のバイト数の上限。token の数はバイト数を超えないとみなす
 * (仮説: tokenizer は 1 バイト以上の塊を 1 token にするため。未確認のため、呼び出しごとに usage を記録して確かめる)。
 * 25,000: 記録の上限 (gut_posts.ts の GUT_POST_REQUEST_LIMITS) いっぱいの投稿の依頼の文が約 1 万 2 千バイトで (単体テストで測る)、倍の余裕を持たせた
 */
export const MAX_TEXT_INPUT_BYTES = 25_000;

/** 画像 1 枚の token の上限。Claude の vision の資料の、高い解像度の上限 (長辺 2576px) の 4,784 token。これより大きい画像は API が縮めてから数える */
export const MAX_IMAGE_TOKENS = 4_784;

/** 1 回の呼び出しの出力 (思考を含む) の token の上限。`max_tokens` に渡す。4,000: 投稿 8 件の JSON (1 件 200 token 程度) と短い思考が収まる量 */
export const MAX_OUTPUT_TOKENS = 4_000;

/** 1 か月の費用の上限 (USD)。owner の答え (issue #21 の表) */
export const MONTHLY_BUDGET_USD = 10;

/** 1 回の呼び出しの最悪の費用 (USD)。入力 (文と画像) と出力が上限いっぱいの時 */
export const WORST_CASE_USD_PER_CALL =
  (MAX_TEXT_INPUT_BYTES + MAX_IMAGE_TOKENS) * INPUT_USD_PER_TOKEN + MAX_OUTPUT_TOKENS * OUTPUT_USD_PER_TOKEN;

/**
 * 全体の 1 日の呼び出しの上限。写真の解析と投稿の生成で共有する。
 * 60: 60 回 × 31 日 × 最悪の費用 (約 0.00498 USD) = 約 9.26 USD で、1 か月が 31 日でも月 10 USD を超えない数 (単体テストで確かめる)
 */
export const GLOBAL_DAILY_AI_CALL_LIMIT = 60;

/** 1 人 1 日の呼び出しの上限。10: 写真 3 食分と、記録を変えるたびの投稿の作り直し数回が収まり、1 人が全体の上限を使い切らない数 */
export const USER_DAILY_AI_CALL_LIMIT = 10;

/** 日本時間 (UTC+9) の日付を `YYYY-MM-DD` で返す。1 日の回数を数える単位 */
export function jstDateString(dateTime: Date): string {
  // 9 時間: 日本標準時は夏時間の無い UTC+9 のため
  return new Date(dateTime.getTime() + 9 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

/**
 * `aiDailyCounts/{date}` の文書の期限の日時 (`expireDateTime`。Firestore の TTL で消える)。`date` (日本時間の `YYYY-MM-DD`) の次の日の日本時間の 0 時。
 * 上限の判定に使うのはその日の回数だけで、その日が過ぎた後に、データを全部消した利用者の uid と回数 (`deletedUserCounts`) を残さないため。
 * 書く時刻ではなく文書の日付から求める: 0 時をまたいで前の日の `now` のまま次の日の文書に書いても、同じ文書に同じ期限を書くため
 */
export function aiDailyCountExpireDateTime(date: string): Date {
  // 15 時 (UTC): 日本時間 (UTC+9) の次の日の 0 時
  return new Date(`${date}T15:00:00Z`);
}

/**
 * 利用者 1 人の、その日の回数 (`users/{uid}` の `DAILY_COUNT_FIELDS` の `userField` のフィールド)。
 * `publicGuts/{uid}` ではなく `users/{uid}` に置く: 公開をやめると `publicGuts/{uid}` を消すため、公開し直すだけで回数が 0 に戻らないようにする
 */
export interface DailyCount {
  /** 日本時間の日付 (`YYYY-MM-DD`) */
  date: string;
  /** その日の回数 */
  count: number;
}

/**
 * 1 人 1 日の上限で数える回数を持つ `users/{uid}` のフィールド (`userField`) と、データを全部消した利用者のその日の回数を残す
 * `aiDailyCounts/{日付}` のフィールド (`deletedUserField`。`{uid}` をキーにした回数の map)。
 * 消した後も同じ利用者の回数を数え続け、データを消すたびに回数を戻して上限をすり抜けさせないため (`deleteUserKeepingDailyCounts`)。
 * AI の呼び出しの回数のほかに、端末が作った投稿を受け取った数・うんちの知らせの数・通報の数も残す (owner の答え。issue #154)
 */
export const DAILY_COUNT_FIELDS = {
  /** AI の呼び出し (`reserveAICall`) */
  aiCall: { userField: "dailyAICall", deletedUserField: "deletedUserCounts" },
  /** 端末から受け取って保存した投稿 (`submitGutPosts`) */
  submittedGutPosts: { userField: "dailySubmittedGutPosts", deletedUserField: "deletedUserSubmittedGutPostCounts" },
  /** うんちの知らせ (`noticeStool`) */
  stoolNotices: { userField: "dailyStoolNotices", deletedUserField: "deletedUserStoolNoticeCounts" },
  /** 通報 (`reportGut`) */
  reports: { userField: "dailyReports", deletedUserField: "deletedUserReportCounts" },
} as const;

/** `DAILY_COUNT_FIELDS` の 1 つ (1 種類の回数) */
export type DailyCountField = (typeof DAILY_COUNT_FIELDS)[keyof typeof DAILY_COUNT_FIELDS];

/**
 * 利用者のその日 (`date`。日本時間の `YYYY-MM-DD`) の `field` の回数を返す。`user` は `users/{uid}`、`dailyCounts` は `aiDailyCounts/{date}` の文書 (無くてもよい)。
 * 利用者の回数と、データを消す前の回数 (`deletedUserField`) の大きい方を返す。利用者の回数の日付が `date` より前なら 0 回として数える。
 * `date` より後の日付の回数がある時 (0 時をまたいで、前の日に始めた書き込みが次の日の書き込みより後に来た時) は null を返す: 呼び出し側は何も書かない。
 * 前の日の日付で書くと、次の日の回数を戻し、1 人 1 日の上限を超えられてしまうため
 */
export function currentDailyCount({
  user,
  dailyCounts,
  field,
  uid,
  date,
}: {
  user: DocumentSnapshot;
  dailyCounts: DocumentSnapshot;
  field: DailyCountField;
  uid: string;
  date: string;
}): number | null {
  const userDailyCount = user.get(field.userField) as DailyCount | undefined;
  // YYYY-MM-DD の文字列は、文字列の順が日付の順と同じ
  if (userDailyCount !== undefined && userDailyCount.date > date) {
    return null;
  }
  return Math.max(
    userDailyCount?.date === date ? userDailyCount.count : 0,
    (dailyCounts.get(new FieldPath(field.deletedUserField, uid)) as number | undefined) ?? 0,
  );
}

/**
 * 今の回数から、もう 1 回呼んでよいかを決める。`deletedUserCount` は、この利用者がその日にデータを消す前に呼んだ回数 (`deleteUserKeepingDailyCounts`) で、
 * 利用者の回数はこれと `userDailyAICall` の大きい方から数える。呼んでよい時は、予約した後の利用者の回数と全体の回数を返す。
 * `userDailyAICall` の日付が `date` より前 (前の日の回数) の時は 0 回として数える。
 * `date` より後の日付の回数がある時 (0 時をまたいで、前の日に始めた予約が次の日の予約より後に書かれる時) は断る:
 * 前の日の日付で書くと、次の日の回数を 1 回に戻し、1 人 1 日の上限を超えて呼べてしまうため
 */
export function decideAICallReservation({
  userDailyAICall,
  deletedUserCount,
  globalCount,
  date,
}: {
  userDailyAICall: DailyCount | null;
  deletedUserCount: number;
  globalCount: number;
  date: string;
}): { allowed: false } | { allowed: true; userCount: number; globalCount: number } {
  // YYYY-MM-DD の文字列は、文字列の順が日付の順と同じ
  if (userDailyAICall !== null && userDailyAICall.date > date) {
    return { allowed: false };
  }
  const userCount = Math.max(userDailyAICall?.date === date ? userDailyAICall.count : 0, deletedUserCount);
  if (userCount >= USER_DAILY_AI_CALL_LIMIT || globalCount >= GLOBAL_DAILY_AI_CALL_LIMIT) {
    return { allowed: false };
  }
  return { allowed: true, userCount: userCount + 1, globalCount: globalCount + 1 };
}

/**
 * Claude を呼ぶ前に 1 回分を予約する。`users/{uid}` と `aiDailyCounts/{日本時間の日付}` を 1 つの transaction で読んで書く。
 * 上限に達していれば何も書かずに false を返す。`users/{uid}` が無ければ作る (createdDateTime を入れる)。
 * 予約した後に Claude の呼び出しが失敗しても回数は戻さない (失敗を繰り返す呼び出しで費用が増えないようにするため)。
 */
export async function reserveAICall({ firestore, uid, now }: { firestore: Firestore; uid: string; now: Date }): Promise<boolean> {
  const date = jstDateString(now);
  const userReference = firestore.collection("users").doc(uid);
  const dailyCountReference = firestore.collection("aiDailyCounts").doc(date);
  return firestore.runTransaction(async (transaction) => {
    const [userSnapshot, dailyCountSnapshot] = await transaction.getAll(userReference, dailyCountReference);
    const decision = decideAICallReservation({
      userDailyAICall: (userSnapshot.get("dailyAICall") as DailyCount | undefined) ?? null,
      deletedUserCount: (dailyCountSnapshot.get(new FieldPath("deletedUserCounts", uid)) as number | undefined) ?? 0,
      globalCount: (dailyCountSnapshot.get("count") as number | undefined) ?? 0,
      date,
    });
    if (!decision.allowed) {
      return false;
    }
    transaction.set(
      userReference,
      {
        id: uid,
        dailyAICall: { date, count: decision.userCount },
        ...(userSnapshot.exists ? {} : { createdDateTime: Timestamp.fromDate(now) }),
      },
      { merge: true },
    );
    transaction.set(
      dailyCountReference,
      { id: date, count: FieldValue.increment(1), expireDateTime: Timestamp.fromDate(aiDailyCountExpireDateTime(date)) },
      { merge: true },
    );
    return true;
  });
}

/**
 * データを消す利用者の `users/{uid}` を消し、その日の回数 (`DAILY_COUNT_FIELDS` の各回数) を `aiDailyCounts/{日付}` の `deletedUserField` の `{uid}` に移す (`deleteMyData` が呼ぶ)。
 * 読む・移す・消すを 1 つの transaction で行う: 回数を数える関数 (`reserveAICall` 等) も同じ文書を transaction で読み書きするため、どちらかが先に終わり、
 * 増えた回数を移さずに消すことがない。`users/{uid}` の下のコレクション (Following・Block) は消さない (呼び出し側が消す)。
 * 移すのは `now` の日本時間の日付 (今日) か、それより後の日の回数だけにする: 上限の判定に使うのはその日の回数だけで、消した利用者の uid を前の日の文書に残さないため
 * (後の日: 消し始めた後に 0 時をまたぎ、次の日の書き込みが先に終わった時の回数)。回数はその回数の日付の文書に移し、移した回数が既にある時 (同じ日に何度も消した時) は大きい方を残す。
 * 移した回数は、その日が過ぎた後に文書ごと期限 (`aiDailyCountExpireDateTime`) で消える
 */
export async function deleteUserKeepingDailyCounts({ firestore, uid, now }: { firestore: Firestore; uid: string; now: Date }): Promise<void> {
  const userReference = firestore.collection("users").doc(uid);
  await firestore.runTransaction(async (transaction) => {
    const user = await transaction.get(userReference);
    const keptCounts = Object.values(DAILY_COUNT_FIELDS).flatMap((field) => {
      const dailyCount = user.get(field.userField) as DailyCount | undefined;
      // YYYY-MM-DD の文字列は、文字列の順が日付の順と同じ
      return dailyCount !== undefined && dailyCount.date >= jstDateString(now) ? [{ field, dailyCount }] : [];
    });
    // transaction は書く前に読み終える必要があるため、移す先 (回数の日付ごとの文書) を先に全部読む
    for (const dailyCounts of keptCounts.length === 0
      ? []
      : await transaction.getAll(
          ...[...new Set(keptCounts.map(({ dailyCount }) => dailyCount.date))].map((date) => firestore.collection("aiDailyCounts").doc(date)),
        )) {
      const date = dailyCounts.id;
      transaction.set(
        dailyCounts.ref,
        {
          id: date,
          expireDateTime: Timestamp.fromDate(aiDailyCountExpireDateTime(date)),
          ...Object.fromEntries(
            keptCounts
              .filter(({ dailyCount }) => dailyCount.date === date)
              .map(({ field, dailyCount }) => [
                field.deletedUserField,
                { [uid]: Math.max(dailyCount.count, (dailyCounts.get(new FieldPath(field.deletedUserField, uid)) as number | undefined) ?? 0) },
              ]),
          ),
        },
        { merge: true },
      );
    }
    transaction.delete(userReference);
  });
}
