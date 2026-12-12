#!/bin/bash
# Claude の道の投稿を、PCC の道と同じ指示の文・記録の文 (main.swift の pcc が <out-dir> に書いたもの) で作り、
# <out-dir>/claude-answers.json に書く。リポジトリの直下から実行する。使い方は README.md
#   bash tools/gut-post-comparison/run-claude.sh <out-dir> <runs>
# 本番のサーバー (functions/src/claude.ts) と同じモデル・effort・答えの形 (gut_posts.ts の schema) にするが、呼ぶのは本番の API ではなく
# claude -p (Claude Code の CLI)。記録の文は llm_usage.py が stdin から読んで claude -p に渡す。本番の callable は 1 人 1 日の回数の上限に数えられ、腸を公開しているアカウントでは投稿が保存されるため使わない
set -euo pipefail

# 呼び出しごとの usage を記録する共通ヘルパー。リポジトリの外 (castle の skill) にあるため、無い Mac では 1 回目の前に止める
if [ ! -f ~/.claude/skills/_shared/scripts/llm_usage.py ]; then
  echo "~/.claude/skills/_shared/scripts/llm_usage.py が無い (呼び出しごとの usage を記録する共通ヘルパー)" >&2
  exit 1
fi

out_dir=$(cd "$1" && pwd)
runs=$2
# 利用者の CLAUDE.md・hook・設定を読ませない (本番のサーバーと同じく、渡した指示の文だけで答えさせるため)。
# 何も無いディレクトリで起動し、設定はプロジェクトの分だけ読む (そのディレクトリには無い)。2026-12-12 の実測で、入力が 1 回あたり約 30 万 token から約 4,600 token (指示の文と記録の文の分) になった
empty_dir=$(mktemp -d)
model=$(sed -n 's/^export const CLAUDE_MODEL = "\(.*\)";$/\1/p' functions/src/ai_call_limit.ts)
schema=$(jq -c '{type: "object", properties: {posts: {type: "array", items: {type: "object", properties: {authorName: {type: "string"}, authorHandle: {type: "string"}, authorBacteriumID: {type: "string", enum: [.bacteria[].id]}, text: {type: "string"}}, required: ["authorName", "authorHandle", "authorBacteriumID", "text"], additionalProperties: false}}}, required: ["posts"], additionalProperties: false}' Kingram/Resources/Master.json)
export LLM_USAGE_RUN_ID=${LLM_USAGE_RUN_ID:-gut-post-comparison-$(date +%Y%m%d%H%M%S)}

answers=()
for request_id in $(jq -r '.[].id' tools/gut-post-comparison/requests.json); do
  for attempt in $(seq 1 "$runs"); do
    start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
    # --timeout 300: 2026-12-12 の実測で 1 回は 5〜10 秒だった。ふだんの 30 倍の待ちで、止まった呼び出しだけを失敗に数える
    if body=$(cd "$empty_dir" && python3 ~/.claude/skills/_shared/scripts/llm_usage.py exec --caller kingram:gut-post-comparison --target "\"$request_id\"" --no-codex-fallback --timeout 300 -- \
      claude -p --model "$model" --effort low --tools "" --no-session-persistence --setting-sources project --disable-slash-commands --strict-mcp-config \
      --system-prompt "$(cat "$out_dir/instructions.txt")" --json-schema "$schema" < "$out_dir/prompt-$request_id.txt" 2> "$out_dir/claude-stderr.txt"); then
      error=null
      drafts=$(jq -c '.posts' <<< "$body" 2> /dev/null || echo null)
      if [ "$drafts" = null ]; then
        error=$(jq -Rs . <<< "答えが JSON の形でない: $body")
      fi
    else
      drafts=null
      error=$(jq -Rs . < "$out_dir/claude-stderr.txt")
    fi
    answers+=("$(jq -nc --arg id "$request_id" --argjson attempt "$attempt" --argjson seconds "$(echo "$(perl -MTime::HiRes=time -e 'printf "%.3f", time') - $start" | bc)" --argjson drafts "$drafts" --argjson error "$error" \
      '{requestID: $id, attempt: $attempt, seconds: $seconds, drafts: $drafts, error: $error}')")
    echo "claude $request_id #$attempt: $( [ "$error" = null ] && echo ok || echo failed )"
  done
done
printf '%s\n' "${answers[@]}" | jq -s . > "$out_dir/claude-answers.json"
python3 ~/.claude/skills/_shared/scripts/llm_usage.py report --run-id "$LLM_USAGE_RUN_ID"
