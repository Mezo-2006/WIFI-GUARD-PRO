#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2154  # sourced by run_tests.sh (provides TESTS_DIR, FIX, assert_*)
# Tests for the AI assistant — modules/06-agent (no network, no API key needed)
if ! command -v jq >/dev/null 2>&1; then
    echo "  (jq not installed — skipping agent tests)"
else
source "$TESTS_DIR/../modules/06-agent/chat_agent.sh"
AGENT_PROVIDER=anthropic

# ── masking ─────────────────────────────────────────────────────────────────
assert_eq "redact: public IP masked"  "peer <public-ip> ok" "$(echo 'peer 41.33.10.20 ok' | agent_redact)"
assert_eq "redact: LAN IP kept"       "gw 192.168.1.1"      "$(echo 'gw 192.168.1.1' | agent_redact)"
assert_eq "redact: public DNS kept"   "dns 1.1.1.1 8.8.8.8" "$(echo 'dns 1.1.1.1 8.8.8.8' | agent_redact)"
assert_eq "redact: 172.16/12 kept"    "172.20.0.1"          "$(echo '172.20.0.1' | agent_redact)"
assert_eq "redact: MAC shortened"     "mac 3c:22:fb:**:**:**" "$(echo 'mac 3c:22:fb:11:22:33' | agent_redact)"
assert_eq "redact: off when sharing"  "41.33.10.20"         "$(echo '41.33.10.20' | AGENT_SHARE_IDENTIFIERS=1 agent_redact)"

# ── tool catalogue ──────────────────────────────────────────────────────────
tj=$(agent_tools_json)
assert_eq "tools: valid JSON array"   "array" "$(jq -r type <<<"$tj")"
assert_true "tools: every tool is strict + closed" \
    "jq -e 'all(.[]; .strict==true and .input_schema.additionalProperties==false)' <<<\"\$tj\" >/dev/null"
assert_true "tools: every action tool is defined" \
    "for t in $AGENT_ACTION_TOOLS; do jq -e --arg t \$t 'any(.[]; .name==\$t)' <<<\"\$tj\" >/dev/null || exit 1; done"
assert_eq "tools: deterministic order" "$tj" "$(agent_tools_json)"

# ── validation & safety ─────────────────────────────────────────────────────
assert_true "valid host accepted"       "agent_valid_host example.com"
assert_true "shell metachar rejected"   "! agent_valid_host 'a;rm -rf /'"
assert_eq "unknown tool"                "unknown tool: nope" "$(agent_tool_call nope '{}')"
assert_eq "ping_host rejects injection" "invalid host" "$(agent_tool_call ping_host '{"host":"x;id"}')"
assert_eq "change_setting rejects key"  "rejected: invalid key or value" "$(agent_tool_call change_setting '{"key":"REPORT_DIR","value":"/"}')"
assert_eq "change_setting rejects value" "rejected: invalid key or value" "$(agent_tool_call change_setting '{"key":"THEME","value":"neon"}')"
assert_eq "set_dns rejects non-IP"      "servers must be IPv4 addresses separated by spaces" "$(agent_tool_call set_dns '{"servers":"1.1.1.1; reboot"}')"
cfg_before=$(cat "$WGP_CONFIG_USER" 2>/dev/null)
out=$(AGENT_AUTO_CONFIRM=no agent_tool_call change_setting '{"key":"THEME","value":"ocean"}')
assert_eq "action refused → says so"    "The user declined this action." "$out"
assert_eq "action refused → no change"  "$cfg_before" "$(cat "$WGP_CONFIG_USER" 2>/dev/null)"
assert_eq "wifi_radio rejects state"    "state must be on or off" "$(agent_tool_call wifi_radio '{"state":"maybe"}')"
assert_eq "flush_dns declined"          "The user declined this action. Do not retry; suggest the manual command instead." \
    "$(AGENT_AUTO_CONFIRM=no agent_tool_call flush_dns '{}')"
assert_eq "output is capped" "$AGENT_TOOL_MAX_BYTES" "$(head -c 9000 /dev/zero | tr '\0' x | agent_clip | wc -c | tr -d ' ')"

# ── SSE parsing ─────────────────────────────────────────────────────────────
assert_eq "stream: live text" "Your Wi-Fi is healthy." "$(_llm_text_filter < "$FIX/sse_text.sse")"
a=$(llm_assemble "$FIX/sse_text.sse")
assert_eq "assemble: text block"  "Your Wi-Fi is healthy." "$(jq -r '.blocks[0].text' <<<"$a")"
assert_eq "assemble: stop reason" "end_turn"               "$(jq -r .stop <<<"$a")"
assert_eq "assemble: cache usage" "100"                    "$(jq -r .usage.cache_read_input_tokens <<<"$a")"
a=$(llm_assemble "$FIX/sse_tool.sse")
assert_eq "assemble: stop tool_use"  "tool_use"   "$(jq -r .stop <<<"$a")"
assert_eq "assemble: tool name"      "recent_log" "$(jq -r '.blocks[1].name' <<<"$a")"
assert_eq "assemble: tool input"     "5"          "$(jq -r '.blocks[1].input.lines' <<<"$a")"
assert_eq "assemble: no scratch key" "false"      "$(jq -r '.blocks[1] | has("_json")' <<<"$a")"

# ── request body ────────────────────────────────────────────────────────────
printf 'sys' > "$WGP_STATE_DIR/sys.md"; echo '[{"role":"user","content":"hi"}]' > "$WGP_STATE_DIR/m.json"; echo "$tj" > "$WGP_STATE_DIR/t.json"
b=$(llm_build_body claude-haiku-5-5 low 512 "$WGP_STATE_DIR/sys.md" "$WGP_STATE_DIR/t.json" "$WGP_STATE_DIR/m.json")
assert_eq "body: model"    "claude-haiku-5-5" "$(jq -r .model <<<"$b")"
assert_eq "body: effort"   "low"              "$(jq -r .output_config.effort <<<"$b")"
assert_eq "body: streaming" "true"            "$(jq -r .stream <<<"$b")"
assert_eq "body: cached"   "ephemeral"        "$(jq -r .cache_control.type <<<"$b")"
assert_eq "body: no sampling params" "false"  "$(jq -r 'has("temperature") or has("top_p")' <<<"$b")"

# ── end-to-end tool loop with a recorded (mock) API ─────────────────────────
export AGENT_MOCK_DIR="$WGP_STATE_DIR/mock"; mkdir -p "$AGENT_MOCK_DIR"
cp "$FIX/sse_tool.sse" "$AGENT_MOCK_DIR/1.sse"; cp "$FIX/sse_text.sse" "$AGENT_MOCK_DIR/2.sse"
AGENT_TOOLS_FILE=$(mktemp); agent_reset; AGENT_FIRST=0
printf '2026-12-01 12:00:00 test log line\n' > "$WGP_LOG_FILE"
out=$(agent_turn "is my wifi ok?" 2>&1)
assert_true "loop: final answer streamed"   "[[ \"\$out\" == *'Your Wi-Fi is healthy.'* ]]"
assert_true "loop: tool call announced"     "[[ \"\$out\" == *'recent_log'* ]]"
assert_eq "loop: 4 messages in history"     "4" "$(jq length "$AGENT_MESSAGES")"
assert_eq "loop: tool_result sent back"     "tool_result" "$(jq -r '.[2].content[0].type' "$AGENT_MESSAGES")"
assert_eq "loop: result matches tool_use id" "toolu_01"   "$(jq -r '.[2].content[0].tool_use_id' "$AGENT_MESSAGES")"
assert_true "loop: result holds log text"   "jq -r '.[2].content[0].content' \"\$AGENT_MESSAGES\" | grep -q 'test log line'"
unset AGENT_MOCK_DIR; rm -f "$AGENT_TOOLS_FILE"; unset tj a b out cfg_before
fi

# ── Gemini adapter ──────────────────────────────────────────────────────────
if command -v jq >/dev/null 2>&1; then
AGENT_PROVIDER=gemini
assert_eq "gemini: default model" "gemini-flash-latest" "$(AGENT_MODEL='' agent_model)"
assert_eq "gemini: stream text"   "Your Wi-Fi is healthy." "$(_llm_text_filter < "$FIX/gemini_text.sse")"
a=$(llm_assemble "$FIX/gemini_text.sse")
assert_eq "gemini: text merged"   "Your Wi-Fi is healthy." "$(jq -r '.blocks[0].text' <<<"$a")"
assert_eq "gemini: end_turn"      "end_turn" "$(jq -r .stop <<<"$a")"
a=$(llm_assemble "$FIX/gemini_tool.sse")
assert_eq "gemini: tool_use stop" "tool_use"   "$(jq -r .stop <<<"$a")"
assert_eq "gemini: tool name"     "recent_log" "$(jq -r '.blocks[1].name' <<<"$a")"
assert_eq "gemini: tool args"     "5"          "$(jq -r '.blocks[1].input.lines' <<<"$a")"
assert_eq "gemini: keeps thoughtSignature" "SIG123" "$(jq -r '.blocks[1].thoughtSignature' <<<"$a")"
tid=$(jq -r '.blocks[1].id' <<<"$a")
hist=$(jq -nc --argjson a "$a" --arg id "$tid" '[{role:"user",content:"hi"},{role:"assistant",content:$a.blocks},
        {role:"user",content:[{type:"tool_result",tool_use_id:$id,content:"log line"}]}]')
c=$(_gemini_contents <<<"$hist")
assert_eq "gemini: roles"           "user model user" "$(jq -r 'map(.role)|join(" ")' <<<"$c")"
assert_eq "gemini: functionCall out" "recent_log" "$(jq -r '.[1].parts[1].functionCall.name' <<<"$c")"
assert_eq "gemini: signature echoed" "SIG123"    "$(jq -r '.[1].parts[1].thoughtSignature' <<<"$c")"
assert_eq "gemini: functionResponse name" "recent_log" "$(jq -r '.[2].parts[0].functionResponse.name' <<<"$c")"
assert_eq "gemini: functionResponse text" "log line"  "$(jq -r '.[2].parts[0].functionResponse.response.result' <<<"$c")"
gt=$(agent_tools_json | _gemini_tools)
assert_eq "gemini tools: one declaration list" "1" "$(jq 'length' <<<"$gt")"
assert_true "gemini tools: no strict / additionalProperties" "! grep -q 'additionalProperties\|strict' <<<\"\$gt\""
assert_true "gemini tools: no-arg tool has no parameters" "jq -e '.[0].functionDeclarations[] | select(.name==\"get_snapshot\") | has(\"parameters\") | not' <<<\"\$gt\" >/dev/null"
assert_eq "gemini tools: params kept" "host" "$(jq -r '.[0].functionDeclarations[] | select(.name=="ping_host") | .parameters.required[0]' <<<"$gt")"
echo '[{"role":"user","content":"hi"}]' > "$WGP_STATE_DIR/m.json"; agent_tools_json > "$WGP_STATE_DIR/t.json"; printf sys > "$WGP_STATE_DIR/sys.md"
b=$(llm_build_body gemini-flash-latest low 512 "$WGP_STATE_DIR/sys.md" "$WGP_STATE_DIR/t.json" "$WGP_STATE_DIR/m.json")
assert_eq "gemini body: system"    "sys" "$(jq -r '.systemInstruction.parts[0].text' <<<"$b")"
assert_eq "gemini body: max tokens" "512" "$(jq -r '.generationConfig.maxOutputTokens' <<<"$b")"
err='{"error":{"code":429,"message":"quota","status":"RESOURCE_EXHAUSTED"}}'
echo "$err" > "$WGP_STATE_DIR/e.json"
assert_true "gemini: error body is not ok" "! _llm_ok '$WGP_STATE_DIR/e.json'"
assert_eq "gemini: error parsed" "RESOURCE_EXHAUSTED	quota" "$(_llm_error "$WGP_STATE_DIR/e.json")"

# full loop through the Gemini mock
export AGENT_MOCK_DIR="$WGP_STATE_DIR/mock2"; mkdir -p "$AGENT_MOCK_DIR"
cp "$FIX/gemini_tool.sse" "$AGENT_MOCK_DIR/1.sse"; cp "$FIX/gemini_text.sse" "$AGENT_MOCK_DIR/2.sse"
AGENT_TOOLS_FILE=$(mktemp); agent_reset; AGENT_FIRST=0
out=$(agent_turn "is my wifi ok?" 2>&1)
assert_true "gemini loop: answer streamed" "[[ \"\$out\" == *'Your Wi-Fi is healthy.'* ]]"
assert_eq "gemini loop: 4 messages"        "4" "$(jq length "$AGENT_MESSAGES")"
assert_true "gemini loop: log text returned" "jq -r '.[2].content[0].content' \"\$AGENT_MESSAGES\" | grep -q 'test log line'"
unset AGENT_MOCK_DIR; rm -f "$AGENT_TOOLS_FILE"; unset a c gt b err hist tid out
fi

# ── OpenAI-compatible adapter (Hugging Face / Groq / OpenRouter / Ollama) ────
if command -v jq >/dev/null 2>&1; then
AGENT_PROVIDER=huggingface
assert_eq "hf: kind"          "openai" "$(agent_kind)"
assert_eq "hf: url"           "https://router.huggingface.co/v1/chat/completions" "$(agent_url)"
assert_eq "groq: default model" "llama-3.3-70b-versatile" "$(AGENT_PROVIDER=groq AGENT_MODEL='' agent_model)"
assert_eq "ollama: no key needed" "ollama" "$(AGENT_PROVIDER=ollama agent_key)"
assert_eq "hf: key file name" "agent.huggingface.key" "$(basename "$(agent_key_file)")"
assert_eq "hf: stream text"   "Your Wi-Fi is healthy." "$(_llm_text_filter < "$FIX/oa_text.sse")"
a=$(llm_assemble "$FIX/oa_text.sse")
assert_eq "hf: text block"    "Your Wi-Fi is healthy." "$(jq -r '.blocks[0].text' <<<"$a")"
assert_eq "hf: end_turn"      "end_turn" "$(jq -r .stop <<<"$a")"
a=$(llm_assemble "$FIX/oa_tool.sse")
assert_eq "hf: tool_use stop" "tool_use"   "$(jq -r .stop <<<"$a")"
assert_eq "hf: tool id kept"  "call_abc"   "$(jq -r '.blocks[1].id' <<<"$a")"
assert_eq "hf: tool name"     "recent_log" "$(jq -r '.blocks[1].name' <<<"$a")"
assert_eq "hf: args reassembled" "5"       "$(jq -r '.blocks[1].input.lines' <<<"$a")"
hist=$(jq -nc --argjson a "$a" '[{role:"user",content:"hi"},{role:"assistant",content:$a.blocks},
        {role:"user",content:[{type:"tool_result",tool_use_id:"call_abc",content:"log line"}]}]')
echo "$hist" > "$WGP_STATE_DIR/h.json"; printf 'SYS' > "$WGP_STATE_DIR/s.md"
m=$(_openai_messages "$WGP_STATE_DIR/s.md" "$WGP_STATE_DIR/h.json")
assert_eq "hf msgs: roles" "system user assistant tool" "$(jq -r 'map(.role)|join(" ")' <<<"$m")"
assert_eq "hf msgs: tool_calls name"   "recent_log" "$(jq -r '.[2].tool_calls[0].function.name' <<<"$m")"
assert_eq "hf msgs: arguments is a JSON string" '{"lines":5}' "$(jq -r '.[2].tool_calls[0].function.arguments' <<<"$m")"
assert_eq "hf msgs: tool result id"    "call_abc" "$(jq -r '.[3].tool_call_id' <<<"$m")"
ot=$(agent_tools_json | _openai_tools)
assert_true "hf tools: function type + no strict" "jq -e 'all(.[]; .type==\"function\" and (.function|has(\"strict\")|not))' <<<\"\$ot\" >/dev/null"
assert_true "hf tools: every tool has parameters" "jq -e 'all(.[]; .function.parameters.type==\"object\")' <<<\"\$ot\" >/dev/null"
agent_tools_json > "$WGP_STATE_DIR/t.json"
b=$(llm_build_body "x/y:fastest" low 300 "$WGP_STATE_DIR/s.md" "$WGP_STATE_DIR/t.json" "$WGP_STATE_DIR/h.json")
assert_eq "hf body: stream"  "true" "$(jq -r .stream <<<"$b")"
assert_eq "hf body: model"   "x/y:fastest" "$(jq -r .model <<<"$b")"
echo '{"error":"Rate limit reached"}' > "$WGP_STATE_DIR/e.json"
assert_true "hf: string error not ok" "! _llm_ok '$WGP_STATE_DIR/e.json'"
assert_eq "hf: string error parsed" "	Rate limit reached" "$(_llm_error "$WGP_STATE_DIR/e.json")"
# key sanity check on save
assert_true "save_key rejects a command" "! AGENT_KEY_FILE='$WGP_STATE_DIR/k.key' agent_save_key './wifiguard.sh --ask' 2>/dev/null"
assert_true "save_key accepts a key"     "AGENT_KEY_FILE='$WGP_STATE_DIR/k.key' agent_save_key hf_abcdefghijklmnopqrstuvwxyz1234 2>/dev/null"
assert_eq "save_key mode 600"            "600" "$(stat -c %a "$WGP_STATE_DIR/k.huggingface.key")"
# loop
export AGENT_MOCK_DIR="$WGP_STATE_DIR/mock3"; mkdir -p "$AGENT_MOCK_DIR"
cp "$FIX/oa_tool.sse" "$AGENT_MOCK_DIR/1.sse"; cp "$FIX/oa_text.sse" "$AGENT_MOCK_DIR/2.sse"
AGENT_TOOLS_FILE=$(mktemp); agent_reset; AGENT_FIRST=0
out=$(agent_turn "is my wifi ok?" 2>&1)
assert_true "hf loop: answer streamed" "[[ \"\$out\" == *'Your Wi-Fi is healthy.'* ]]"
assert_eq "hf loop: 4 messages"        "4" "$(jq length "$AGENT_MESSAGES")"
unset AGENT_MOCK_DIR; rm -f "$AGENT_TOOLS_FILE"; unset a m ot b hist out
fi
