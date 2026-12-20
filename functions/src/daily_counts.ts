import { type DocumentSnapshot, FieldPath, type Firestore, Timestamp } from "firebase-admin/firestore";

// 1 人 1 日の上限で数える回数 (受け取った投稿・うんちの知らせ・通報) を、データを全部消しても数え続けるための値と関数。
// 回数を残す文書のコレクション名 `aiDailyCounts` は、Claude の呼び出しの回数を数えていた時の名前のまま使う (本番に文書があり、TTL の設定もこの名前に付いているため)

/** 日本時間 (UTC+9) の日付を `YYYY-MM-DD` で返す。1 日の回数を数える単位 */
export function jstDateString(dateTime: Date): string {
  // 9 時間: 日本標準時は夏時間の無い UTC+9 のため
  return new Date(dateTime.getTime() + 9 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

/**
 * `aiDailyCounts/{date}` の文書の期限の日時 (`expireDateTime`。Firestore の TTL で消える)。`date` (日本時間の `YYYY-MM-DD`) の次の日の日本時間の 0 時。
 * 上限の判定に使うのはその日の回数だけで、その日が過ぎた後に、データを全部消した利用者の uid と回数 (`DAILY_COUNT_FIELDS` の `deletedUserField`) を残さないため。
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
 * 端末が作った投稿を受け取った数・うんちの知らせの数・通報の数を残す (owner の答え。issue #154)
 */
export const DAILY_COUNT_FIELDS = {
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
 * データを消す利用者の `users/{uid}` を消し、その日の回数 (`DAILY_COUNT_FIELDS` の各回数) を `aiDailyCounts/{日付}` の `deletedUserField` の `{uid}` に移す (`deleteMyData` が呼ぶ)。
 * 読む・移す・消すを 1 つの transaction で行う: 回数を数える関数 (`submitGutPosts` 等) も同じ文書を transaction で読み書きするため、どちらかが先に終わり、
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
