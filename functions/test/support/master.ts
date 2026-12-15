import type { Master } from "../../src/master";

/** 単体テストで使う小さな同梱のデータ。1 品ずつ選んだ食材 2 つと成分表から作った食材 1 つ・菌 2 つ・見本の投稿 1 件。 */
export const TEST_MASTER: Master = {
  foods: [
    { id: "food:test:burdock", name: "ごぼう", isCommon: true },
    { id: "food:test:natto", name: "納豆", isCommon: true },
    { id: "food:test:generated-yam", name: "やまのいも 塊根 生", isCommon: false },
  ],
  bacteria: [
    { id: "bacterium:test:bifido", name: "ビフィズス菌" },
    { id: "bacterium:test:lacto", name: "乳酸菌" },
  ],
  sampleGutPosts: [{ author: { name: "ビフィズス菌@意識高い系", handle: "bifido", bacteriumID: "bacterium:test:bifido" }, text: "ごぼう きた" }],
};
