/**
 * Functions の実行サービスアカウント。Claude API の WIF の federation rule が、このサービスアカウントの ID トークンだけを
 * 受け付けるため (anthropic.ts)、全関数をこれで動かす (index.ts の setGlobalOptions)。作り方は documents/adr/0003 の「本番の準備」。
 */
export const FUNCTIONS_SERVICE_ACCOUNT = "kingram-functions@kingram-prod.iam.gserviceaccount.com";
