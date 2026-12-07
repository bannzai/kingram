// アプリの同梱のデータ (食材・菌の一覧と見本の投稿) を functions/master/ に写す。
// Functions のデプロイは functions/ の中だけを上げるため、ビルドとテストの前に写す。正はアプリ側の Kingram/Resources/ の 1 か所。
import { copyFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const functionsDirectory = join(dirname(fileURLToPath(import.meta.url)), "..");
const resourcesDirectory = join(functionsDirectory, "..", "Kingram", "Resources");
const masterDirectory = join(functionsDirectory, "master");

mkdirSync(masterDirectory, { recursive: true });
for (const fileName of ["Master.json", "SampleGutPosts.json"]) {
  copyFileSync(join(resourcesDirectory, fileName), join(masterDirectory, fileName));
}
