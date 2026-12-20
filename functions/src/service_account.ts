/**
 * Functions の実行サービスアカウント。全関数をこれで動かす (index.ts の setGlobalOptions)。作り方は documents/adr/0003 の「本番の準備」。
 * Claude を呼ぶ関数を消した (issue #154) 後も、動かしている関数の実行の主体を変えないために残す
 */
export const FUNCTIONS_SERVICE_ACCOUNT = "kingram-functions@kingram-prod.iam.gserviceaccount.com";
