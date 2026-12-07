import type Anthropic from "@anthropic-ai/sdk";

import { CLAUDE_MODEL, MAX_OUTPUT_TOKENS } from "./ai_call_limit";

/** Claude に構造化した答え (JSON) を求める 1 回の依頼。 */
export interface ClaudeJSONRequest {
  /** system の文 */
  system: string;
  /** user の発言の中身 (画像と文) */
  content: Anthropic.Beta.BetaContentBlockParam[];
  /** 答えの形 (structured outputs の JSON schema) */
  schema: Record<string, unknown>;
}

/** Claude に依頼して、答えの JSON を返す関数。Claude が安全上の理由で答えなかった時 (`stop_reason: refusal`) は null を返す。 */
export type CallClaudeJSON = (request: ClaudeJSONRequest) => Promise<unknown | null>;

/**
 * `createClient` が返すクライアントで Claude を呼ぶ `CallClaudeJSON` を作る。クライアントは最初の呼び出しの時に作る
 * (モジュールの読み込み時に作ると、認証情報の無い Emulator のテストとデプロイ時の関数の検出で throw するため)。
 * 呼び出しごとに usage を console に出す (1 回の費用の見積もり ai_call_limit.ts の仮説を、Cloud Logging で確かめるため)。
 */
export function createCallClaudeJSON(createClient: () => Anthropic): CallClaudeJSON {
  let client: Anthropic | null = null;
  return async ({ system, content, schema }) => {
    client ??= createClient();
    const response = await client.beta.messages.create({
      model: CLAUDE_MODEL,
      max_tokens: MAX_OUTPUT_TOKENS,
      system,
      messages: [{ role: "user", content }],
      // 低い effort: 一覧から選ぶことと短い投稿を作ることで、深い推論が要らないため (claude-api skill「Choosing an effort level」)
      output_config: { effort: "low", format: { type: "json_schema", schema } },
    });
    console.log(JSON.stringify({ message: "claude usage", model: CLAUDE_MODEL, usage: response.usage, stopReason: response.stop_reason }));
    if (response.stop_reason === "refusal") {
      return null;
    }
    const textBlock = response.content.find((block) => block.type === "text");
    if (!textBlock || textBlock.type !== "text") {
      throw new Error(`Claude の応答にテキストがありません (stop_reason: ${response.stop_reason})`);
    }
    return JSON.parse(textBlock.text) as unknown;
  };
}
