import Anthropic from "@anthropic-ai/sdk";
import { oidcFederationProvider } from "@anthropic-ai/sdk/lib/credentials/oidc-federation";
import type { AccessTokenProvider } from "@anthropic-ai/sdk/lib/credentials/types";

// 認証は Workload Identity Federation (WIF) で行い、静的な API キーを持たない (owner の決定。issue #28)。
// Functions の実行サービスアカウント (index.ts の setGlobalOptions) の ID トークンを、Anthropic の短い期限のトークンに交換する。
// 作りは bannzai/snapmon の functions/src/anthropic.ts と同じ。公式: https://platform.claude.com/docs/en/manage-claude/wif-providers/gcp

const ANTHROPIC_BASE_URL = "https://api.anthropic.com";

// audience は Console の federation rule の audience と一致させる。format=full は rule が照合する email のクレームを含めるため。
const GOOGLE_IDENTITY_TOKEN_URL =
  "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity?audience=https://api.anthropic.com&format=full";

/** WIF のトークン交換に使う環境変数の名前。 */
const FEDERATION_ENV_NAMES = [
  "ANTHROPIC_FEDERATION_RULE_ID",
  "ANTHROPIC_ORGANIZATION_ID",
  "ANTHROPIC_SERVICE_ACCOUNT_ID",
  "ANTHROPIC_WORKSPACE_ID",
] as const;

/**
 * kingram-prod で使う WIF の ID (Claude Console の Workload identity で owner が作る rule・organization・service account・workspace)。
 * 秘密ではないためコードに置く (snapmon と同じ)。値は owner が 2026-12-07 に Console の「ワークロードを接続」で作った rule
 * (受け入れる email は kingram-functions@kingram-prod.iam.gserviceaccount.com) の画面が示した ID。
 */
const KINGRAM_PROD_FEDERATION_ENV: Record<(typeof FEDERATION_ENV_NAMES)[number], string> = {
  ANTHROPIC_FEDERATION_RULE_ID: "fdrl_01GYmUm48MBaQQBe2mS3Sqnu",
  ANTHROPIC_ORGANIZATION_ID: "1f64bb71-74d6-4ffc-98d5-3ab3daaa5ceb",
  ANTHROPIC_SERVICE_ACCOUNT_ID: "svac_01GEHUyH1Y24kHQttLwYipj4",
  ANTHROPIC_WORKSPACE_ID: "wrkspc_01C8KX7qsMcpmC7HXyqj8TFE",
};

/**
 * メタデータサーバーから、実行サービスアカウントの Google 署名の ID トークン (JWT) を取得する。
 * 応答が 2xx でなければ throw する (エラーの本文を JWT として交換に送らないため)。
 */
async function fetchGoogleIdentityToken(fetchFunction: typeof fetch): Promise<string> {
  const response = await fetchFunction(GOOGLE_IDENTITY_TOKEN_URL, { headers: { "Metadata-Flavor": "Google" } });
  if (!response.ok) {
    throw new Error(`メタデータサーバーから ID トークンを取得できませんでした (status ${response.status})`);
  }
  return response.text();
}

/**
 * WIF の環境変数 4 つが揃っていれば、ID トークンを Anthropic のアクセストークンに交換する provider を返す。
 * `GCLOUD_PROJECT` が kingram-prod の時は、環境変数に無い ID を kingram-prod の ID で補う。
 * 1 つも無ければ undefined を返す。一部だけある時は設定の誤りとして throw する (本番で API キーの経路へ黙って切り替わらないため)。
 */
export function anthropicFederationProvider({
  env: functionsEnv,
  fetchFunction,
}: {
  env: NodeJS.ProcessEnv;
  fetchFunction: typeof fetch;
}): AccessTokenProvider | undefined {
  const env =
    functionsEnv.GCLOUD_PROJECT === "kingram-prod" ? { ...KINGRAM_PROD_FEDERATION_ENV, ...functionsEnv } : functionsEnv;
  const missingNames = FEDERATION_ENV_NAMES.filter((name) => !env[name]);
  if (missingNames.length === FEDERATION_ENV_NAMES.length) {
    return undefined;
  }
  if (missingNames.length > 0) {
    throw new Error(`WIF の環境変数が足りません: ${missingNames.join(", ")}`);
  }
  return oidcFederationProvider({
    identityTokenProvider: () => fetchGoogleIdentityToken(fetchFunction),
    federationRuleId: env.ANTHROPIC_FEDERATION_RULE_ID!,
    organizationId: env.ANTHROPIC_ORGANIZATION_ID!,
    serviceAccountId: env.ANTHROPIC_SERVICE_ACCOUNT_ID,
    workspaceId: env.ANTHROPIC_WORKSPACE_ID,
    baseURL: ANTHROPIC_BASE_URL,
    fetch: fetchFunction,
  });
}

/**
 * Claude API のクライアントを作る。WIF の環境変数 4 つがあれば WIF で、無ければ `ANTHROPIC_API_KEY` (手元・Emulator 用) で認証する。
 * どちらも無い時と、WIF の環境変数が一部だけの時は throw する。
 * モジュールの読み込み時には呼ばない: Emulator のテストとデプロイ時の関数の検出は、どちらの値も無い環境でモジュールを読むため。
 */
export function createAnthropicClient({ env, fetchFunction }: { env: NodeJS.ProcessEnv; fetchFunction: typeof fetch }): Anthropic {
  const credentials = anthropicFederationProvider({ env, fetchFunction });
  // maxRetries 0: SDK の既定の再試行 (2 回) を止める。回数の上限 (ai_call_limit.ts) は 1 回の予約で Claude への依頼が 1 回だけ出る前提で月の費用を計算しているため
  if (credentials) {
    return new Anthropic({ credentials, fetch: fetchFunction, maxRetries: 0 });
  }
  if (env.ANTHROPIC_API_KEY) {
    return new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, fetch: fetchFunction, maxRetries: 0 });
  }
  throw new Error(`Claude API の認証情報がありません: ${FEDERATION_ENV_NAMES.join(", ")} か ANTHROPIC_API_KEY を設定してください`);
}
