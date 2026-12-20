import { readFileSync } from "node:fs";
import { join } from "node:path";

// アプリの同梱のデータ (Kingram/Resources/) を scripts/copy-master.mjs が functions/master/ に写したものを読む。
// src/ と lib/ はどちらも functions/ の 1 つ下のため、どちらから読んでも ../master を指す。

/** 同梱の食材 1 つのうち、Functions が使う項目 (Kingram/Master/Food.swift と同じ ID と名前)。 */
export interface Food {
  /** 同梱のデータの ID (例: food:mext-8-2023:06084) */
  id: string;
  /** 表示名 (例: ごぼう) */
  name: string;
}

/** 同梱の菌 1 つのうち、Functions が使う項目 (Kingram/Master/Bacterium.swift と同じ ID と名前)。 */
export interface Bacterium {
  /** 同梱のデータの ID (例: bacterium:genus:bifidobacterium) */
  id: string;
  /** 表示名 (例: ビフィズス菌) */
  name: string;
}

/** 同梱の見本の投稿 1 件 (Kingram/Resources/SampleGutPosts.json の 1 件)。投稿に含めてはいけない語を見本が含まないことを単体テストで確かめる。 */
export interface SampleGutPost {
  /** 投稿者 */
  author: { name: string; handle: string; bacteriumID?: string };
  /** 本文 */
  text: string;
}

/** 同梱のデータのうち、Functions が使う一覧。 */
export interface Master {
  /** 同梱の全ての食材。投稿の禁止する語を数える時に、食材の名前の中の語を数えないために使う */
  foods: Food[];
  /** 投稿の書き手にしてよい菌の一覧 */
  bacteria: Bacterium[];
  /** 投稿の書き方の見本 */
  sampleGutPosts: SampleGutPost[];
}

/** functions/master/ のファイルを読み、同梱のデータを返す。ファイルが無い時は throw する (ビルドの前に copy-master を実行していない) */
export function loadMaster(): Master {
  const masterDirectory = join(__dirname, "..", "master");
  const master = JSON.parse(readFileSync(join(masterDirectory, "Master.json"), "utf8")) as {
    foods: Food[];
    bacteria: Bacterium[];
  };
  return {
    foods: master.foods.map(({ id, name }) => ({ id, name })),
    bacteria: master.bacteria.map(({ id, name }) => ({ id, name })),
    sampleGutPosts: JSON.parse(readFileSync(join(masterDirectory, "SampleGutPosts.json"), "utf8")) as SampleGutPost[],
  };
}
