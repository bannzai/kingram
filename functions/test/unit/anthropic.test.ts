import { describe, expect, it } from "vitest";

import { anthropicFederationProvider } from "../../src/anthropic";

/** メタデータサーバーとトークンの交換の呼び出しを記録し、決まった応答を返す fetch を作る。 */
function recordingFetch(): { fetchFunction: typeof fetch; requests: { url: string; body: string | undefined }[] } {
  const requests: { url: string; body: string | undefined }[] = [];
  const fetchFunction: typeof fetch = async (input, init) => {
    const url = String(input);
    requests.push({ url, body: typeof init?.body === "string" ? init.body : undefined });
    if (url.startsWith("http://metadata.google.internal/")) {
      return new Response("google-signed-jwt");
    }
    return new Response(JSON.stringify({ access_token: "sk-ant-oat01-test", expires_in: 600, token_type: "Bearer" }), {
      headers: { "content-type": "application/json" },
    });
  };
  return { fetchFunction, requests };
}

describe("anthropicFederationProvider", () => {
  it("kingram-prod では環境変数が無くても、owner が作った rule の 4 つの ID でトークンを交換する", async () => {
    const { fetchFunction, requests } = recordingFetch();
    const provider = anthropicFederationProvider({ env: { GCLOUD_PROJECT: "kingram-prod" }, fetchFunction });

    expect(provider).toBeDefined();
    expect((await provider!()).token).toBe("sk-ant-oat01-test");
    expect(JSON.parse(requests.find((request) => request.url === "https://api.anthropic.com/v1/oauth/token")!.body!)).toMatchObject({
      assertion: "google-signed-jwt",
      federation_rule_id: "fdrl_01GYmUm48MBaQQBe2mS3Sqnu",
      organization_id: "1f64bb71-74d6-4ffc-98d5-3ab3daaa5ceb",
      service_account_id: "svac_01GEHUyH1Y24kHQttLwYipj4",
      workspace_id: "wrkspc_01C8KX7qsMcpmC7HXyqj8TFE",
    });
  });

  it("kingram-prod 以外のプロジェクトで環境変数が無い時は WIF を使わない", () => {
    const { fetchFunction } = recordingFetch();
    expect(anthropicFederationProvider({ env: { GCLOUD_PROJECT: "kingram-dev" }, fetchFunction })).toBeUndefined();
    expect(anthropicFederationProvider({ env: {}, fetchFunction })).toBeUndefined();
  });

  it("環境変数が一部だけの時は設定の誤りとして throw する", () => {
    const { fetchFunction } = recordingFetch();
    expect(() =>
      anthropicFederationProvider({ env: { ANTHROPIC_FEDERATION_RULE_ID: "fdrl_only" }, fetchFunction }),
    ).toThrow(/ANTHROPIC_ORGANIZATION_ID/);
  });
});
