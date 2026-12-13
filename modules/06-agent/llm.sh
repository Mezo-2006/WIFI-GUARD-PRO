#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ AI Assistant : Claude API client (curl + jq, streaming)
#  modules/06-agent/llm.sh
#
#  • Providers (AGENT_PROVIDER): gemini (free tier, default) · anthropic
#  • llm_stream  : streaming request, prints the answer text live
#  • llm_assemble: turns the raw SSE log into {blocks, stop, usage}
#    (history is always kept in one neutral Anthropic-style shape; the Gemini
#     adapter converts it on the way out and back)
#  • key from $GEMINI_API_KEY / $ANTHROPIC_API_KEY or ~/.config/wifiguard/agent.key
#  • AGENT_MOCK_DIR=<dir> replays <dir>/1.sse, 2.sse … (offline tests)
# =============================================================================
# shellcheck source=../../lib/ui_kit.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/ui_kit.sh"

AGENT_PROVIDER="${AGENT_PROVIDER:-gemini}"
AGENT_KEY_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/wifiguard/agent.key"

# ── provider table ──────────────────────────────────────────────────────────
# kind: anthropic | gemini | openai (any OpenAI-compatible chat API)
agent_kind() { case "$AGENT_PROVIDER" in anthropic) echo anthropic ;; gemini) echo gemini ;; *) echo openai ;; esac; }

agent_url() {
    case "$AGENT_PROVIDER" in
        huggingface) echo "https://router.huggingface.co/v1/chat/completions" ;;
        groq)        echo "https://api.groq.com/openai/v1/chat/completions" ;;
        openrouter)  echo "https://openrouter.ai/api/v1/chat/completions" ;;
        ollama)      echo "${OLLAMA_URL:-http://localhost:11434}/v1/chat/completions" ;;
        *)           echo "${AGENT_API_URL:-}" ;;   # custom OpenAI-compatible endpoint (AGENT_PROVIDER=custom)
    esac
}

# Per-provider defaults; AGENT_MODEL / AGENT_DEEP_MODEL in the config override them
agent_model() {
    [[ -n "${AGENT_MODEL:-}" ]] && { printf '%s' "$AGENT_MODEL"; return; }
    case "$AGENT_PROVIDER" in
        anthropic) echo claude-haiku-5-5 ;;
        huggingface) echo "meta-llama/Llama-3.3-70B-Instruct:fastest" ;;
        groq) echo llama-3.3-70b-versatile ;;
        openrouter) echo "meta-llama/llama-3.3-70b-instruct:free" ;;
        ollama) echo qwen2.5:3b ;;
        *) echo gemini-flash-latest ;;
    esac
}
agent_deep_model() {
    [[ -n "${AGENT_DEEP_MODEL:-}" ]] && { printf '%s' "$AGENT_DEEP_MODEL"; return; }
    case "$AGENT_PROVIDER" in
        anthropic) echo claude-sonnet-5-5 ;;
        huggingface) echo "Qwen/Qwen2.5-72B-Instruct:fastest" ;;
        groq) echo llama-3.3-70b-versatile ;;
        openrouter) echo "meta-llama/llama-3.3-70b-instruct:free" ;;
        ollama) echo qwen2.5:7b ;;
        *) echo gemini-pro-latest ;;
    esac
}

agent_needs_key() { [[ "$AGENT_PROVIDER" != ollama ]]; }
agent_key_file() { printf '%s' "${AGENT_KEY_FILE%.key}.$AGENT_PROVIDER.key"; }

agent_key() {
    local v
    case "$AGENT_PROVIDER" in
        anthropic)   v="${ANTHROPIC_API_KEY:-}" ;;
        huggingface) v="${HF_TOKEN:-${HUGGINGFACE_API_KEY:-}}" ;;
        groq)        v="${GROQ_API_KEY:-}" ;;
        openrouter)  v="${OPENROUTER_API_KEY:-}" ;;
        ollama)      v="ollama" ;;
        *)           v="${GEMINI_API_KEY:-${GOOGLE_API_KEY:-}}" ;;
    esac
    if [[ -n "$v" ]]; then printf '%s' "$v"
    elif [[ -r "$(agent_key_file)" ]]; then tr -d '[:space:]' < "$(agent_key_file)"
    elif [[ "$AGENT_PROVIDER" == gemini && -r "$AGENT_KEY_FILE" ]]; then tr -d '[:space:]' < "$AGENT_KEY_FILE"; fi
}

agent_save_key() {
    local k="$1"
    k="${k#"${k%%[![:space:]]*}"}"; k="${k%"${k##*[![:space:]]}"}"     # trim ends only
    if ! [[ "$k" =~ ^[A-Za-z0-9][A-Za-z0-9._~+=-]{19,}$ ]]; then
        msg_err "That does not look like an API key (paste only the key, no commands or paths)."; return 1
    fi
    local f; f=$(agent_key_file)
    mkdir -p "$(dirname "$f")"
    ( umask 077; printf '%s\n' "$k" > "$f" )
    chmod 600 "$f"
    log_info agent "API key for $AGENT_PROVIDER saved to $f"
}

# agent_ready → 0 when the assistant can run (deps + key or mock)
agent_ready() {
    has_cmd jq && has_cmd curl || return 1
    [[ -n "${AGENT_MOCK_DIR:-}" ]] || ! agent_needs_key || [[ -n "$(agent_key)" ]]
}

agent_not_ready_hint() {
    has_cmd jq   || msg_err "jq is required:  sudo apt install jq"
    has_cmd curl || msg_err "curl is required:  sudo apt install curl"
    [[ -n "$(agent_key)" ]] || msg_warn "No API key for provider '$AGENT_PROVIDER'. Run: wifiguard --agent-key   (free keys: Gemini https://aistudio.google.com/apikey · Hugging Face https://huggingface.co/settings/tokens)"
}

# llm_build_body MODEL EFFORT MAX_TOKENS SYSTEM_FILE TOOLS_FILE MESSAGES_FILE → JSON on stdout
_anthropic_body() {
    jq -n --arg model "$1" --arg effort "$2" --argjson max "$3" \
        --rawfile system "$4" --slurpfile tools "$5" --slurpfile msgs "$6" \
        '{model:$model, max_tokens:$max, stream:true, system:$system,
          tools:$tools[0], messages:$msgs[0],
          output_config:{effort:$effort}, cache_control:{type:"ephemeral"}}'
}

# Raw SSE source for Anthropic
_anthropic_source() {   # _llm_source BODY_FILE
    local hdr; hdr=$(mktemp); chmod 600 "$hdr"
    printf 'x-api-key: %s\nanthropic-version: 2023-06-01\ncontent-type: application/json\n' "$(agent_key)" > "$hdr"
    curl -sS --no-buffer -m 120 -H @"$hdr" -d @"$1" "https://api.anthropic.com/v1/messages"
    rm -f "$hdr"
}

_anthropic_text() {   # SSE → live text on stdout
    sed -u -n 's/^data: //p' | jq --unbuffered -j \
        'select(.type=="content_block_delta" and .delta.type=="text_delta") | .delta.text' 2>/dev/null
}

# llm_stream BODY_FILE RAW_OUT → streams the answer text; 0 ok, 1 API error (message on stderr)
llm_stream() {
    local body="$1" raw="$2" try=0 t0 etype emsg
    t0=$(date +%s%N)
    while true; do
        _llm_source "$body" 2>/dev/null | tee "$raw" | _llm_text_filter
        if _llm_ok "$raw"; then
            [[ -n "${AGENT_DEBUG:-}" ]] && printf '\n%s[debug] %d ms%s\n' "$C_GRAY" $(( ($(date +%s%N) - t0) / 1000000 )) "$C_RESET" >&2
            return 0
        fi
        IFS=$'\t' read -r etype emsg <<<"$(_llm_error "$raw")"
        case "$etype" in overloaded_error|rate_limit_error|api_error|RESOURCE_EXHAUSTED|UNAVAILABLE|INTERNAL|429|500|502|503|rate_limit_exceeded|server_error)
            if ((try < 2)); then try=$((try + 1)); sleep $((try * 2)); continue; fi ;; esac
        printf '%s\n' "${emsg:-Network error: no response from the API}" >&2
        return 1
    done
}

# ── Gemini adapter ──────────────────────────────────────────────────────────
# neutral history → Gemini "contents"
_gemini_contents() {   # stdin: messages JSON array
    jq -c '
      ( [ .[] | select(.role=="assistant") | .content[]? | select(.type=="tool_use") | {(.id): .name} ] | add // {} ) as $names
      | map(
          if .role=="assistant" then
            {role:"model", parts:[ .content[]
                | if .type=="text" then (select(.text != "") | {text:.text})
                  elif .type=="tool_use" then ({functionCall:{name:.name, args:.input}}
                        + (if .thoughtSignature then {thoughtSignature:.thoughtSignature} else {} end))
                  else empty end ]}
          else
            {role:"user", parts:(
                if (.content|type)=="string" then [{text:.content}]
                else [ .content[] | if .type=="tool_result"
                        then {functionResponse:{name:($names[.tool_use_id] // "tool"), response:{result:.content}}}
                        else {text:(.text // "")} end ] end)}
          end)
      | map(select(.parts | length > 0))'
}

# Anthropic-style tools → Gemini functionDeclarations (drops fields Gemini rejects)
_gemini_tools() {
    jq -c '[{functionDeclarations: map(
        {name, description}
        + (if (.input_schema.properties | length) > 0
           then {parameters: (.input_schema | {type, properties, required} | with_entries(select(.value != [])))}
           else {} end))}]'
}

_gemini_body() {   # MODEL EFFORT MAX SYSTEM_FILE TOOLS_FILE MESSAGES_FILE
    local contents tools
    contents=$(_gemini_contents < "$6"); tools=$(_gemini_tools < "$5")
    jq -n --argjson max "$3" --rawfile system "$4" --argjson contents "$contents" --argjson tools "$tools" \
        '{systemInstruction:{parts:[{text:$system}]}, contents:$contents, tools:$tools,
          generationConfig:{maxOutputTokens:$max}}'
}

_gemini_source() {   # BODY_FILE  (model is stored in $AGENT_CALL_MODEL)
    local hdr; hdr=$(mktemp); chmod 600 "$hdr"
    printf 'x-goog-api-key: %s\ncontent-type: application/json\n' "$(agent_key)" > "$hdr"
    curl -sS --no-buffer -m 120 -H @"$hdr" -d @"$1" \
        "https://generativelanguage.googleapis.com/v1beta/models/${AGENT_CALL_MODEL}:streamGenerateContent?alt=sse"
    rm -f "$hdr"
}

_gemini_text() {
    sed -u -n 's/^data: //p' | jq --unbuffered -j \
        '.candidates[0].content.parts[]? | select(.text != null and (.thought // false) == false) | .text' 2>/dev/null
}

_gemini_assemble() {
    sed -n 's/^data: //p' "$1" | jq -sc --arg uid "$(date +%s%N)" '
      [ .[] | select(type=="object") ] as $ev
      | ([ $ev[].candidates[0].content.parts[]? ]) as $parts
      | (reduce $parts[] as $p ([];
            if $p.functionCall then
                . + [ {type:"tool_use", id:("call_" + $uid + "_" + (length|tostring)), name:$p.functionCall.name,
                       input:($p.functionCall.args // {})} + (if $p.thoughtSignature then {thoughtSignature:$p.thoughtSignature} else {} end) ]
            elif ($p.text != null and ($p.thought // false) == false) then
                (if length > 0 and (.[-1].type=="text") then (.[-1].text += $p.text) else . + [{type:"text", text:$p.text}] end)
            else . end)) as $blocks
      | ([ $ev[].candidates[0].finishReason? | select(. != null) ] | last // "STOP") as $fin
      | { blocks: $blocks,
          stop: (if any($blocks[]; .type=="tool_use") then "tool_use"
                 elif ([ $ev[].promptFeedback.blockReason? | select(. != null) ] | length) > 0 then "refusal"
                 elif $fin=="MAX_TOKENS" then "max_tokens"
                 elif ($fin|test("SAFETY|PROHIBITED|BLOCKLIST|RECITATION|SPII")) then "refusal"
                 else "end_turn" end),
          usage: (([ $ev[].usageMetadata? | select(. != null) ] | last) // {}) }'
}

# ── OpenAI-compatible adapter (Hugging Face, Groq, OpenRouter, Ollama) ───────
_openai_messages() { local m; m=$(jq -c '.' "$2" | jq -c --rawfile system "$1" '
      [{role:"system", content:$system}] +
      [ .[] | if .role=="assistant" then
            ( [ .content[]? | select(.type=="text") | .text ] | join("") ) as $t
            | ( [ .content[]? | select(.type=="tool_use")
                  | {id, type:"function", function:{name, arguments:(.input|tojson)}} ] ) as $calls
            | {role:"assistant", content:(if $t=="" then null else $t end)}
              + (if ($calls|length)>0 then {tool_calls:$calls} else {} end)
          elif (.content|type)=="string" then {role:"user", content:.content}
          else (.content[] | if .type=="tool_result"
                    then {role:"tool", tool_call_id:.tool_use_id, content:.content}
                    else {role:"user", content:(.text // "")} end)
          end ]'); printf '%s' "$m"; }

_openai_tools() {
    jq -c 'map({type:"function", function:({name, description}
        + {parameters:(.input_schema | {type, properties, required} | with_entries(select(.value != [])))})})'
}

_openai_body() {   # MODEL EFFORT MAX SYSTEM_FILE TOOLS_FILE MESSAGES_FILE
    local msgs tools
    msgs=$(_openai_messages "$4" "$6"); tools=$(_openai_tools < "$5")
    jq -n --arg model "$1" --argjson max "$3" --argjson msgs "$msgs" --argjson tools "$tools" \
        '{model:$model, messages:$msgs, tools:$tools, tool_choice:"auto", max_tokens:$max, stream:true}'
}

_openai_source() {
    local hdr; hdr=$(mktemp); chmod 600 "$hdr"
    printf 'content-type: application/json\n' > "$hdr"
    agent_needs_key && printf 'authorization: Bearer %s\n' "$(agent_key)" >> "$hdr"
    curl -sS --no-buffer -m 120 -H @"$hdr" -d @"$1" "$(agent_url)"
    rm -f "$hdr"
}

_openai_text() {
    sed -u -n 's/^data: //p' | grep --line-buffered -v '^\[DONE\]' | jq --unbuffered -j \
        '.choices[0].delta.content? | select(type=="string")' 2>/dev/null
}

_openai_assemble() {
    sed -n 's/^data: //p' "$1" | grep -v '^\[DONE\]' | jq -sc --arg uid "$(date +%s%N)" '
      [ .[] | select(type=="object") ] as $ev
      | ([ $ev[].choices[0].delta.content? | select(type=="string") ] | join("")) as $text
      | (reduce ($ev[].choices[0].delta.tool_calls[]?) as $c ({};
            .[($c.index // 0 | tostring)] |= ((. // {id:"", name:"", args:""})
                | .id   = (if ($c.id // "") != "" then $c.id else .id end)
                | .name = (if ($c.function.name // "") != "" then $c.function.name else .name end)
                | .args += ($c.function.arguments // "")))) as $tc
      | ([ $tc | to_entries | sort_by(.key|tonumber) | .[] | (.value + {idx:.key})
           | {type:"tool_use", id:(if .id=="" then "call_" + $uid + "_" + (.idx|tostring) else .id end), name:.name,
              input:(try (.args | if .=="" then {} else fromjson end) catch {})} ]) as $calls
      | ([ $ev[].choices[0].finish_reason? | select(. != null) ] | last // "stop") as $fin
      | { blocks: ((if $text != "" then [{type:"text", text:$text}] else [] end) + $calls)
          , stop: (if ($calls|length) > 0 then "tool_use"
                   elif $fin=="length" then "max_tokens"
                   elif $fin=="content_filter" then "refusal"
                   else "end_turn" end)
          , usage: (([ $ev[].usage? | select(. != null) ] | last) // {}) }'
}

# ── provider dispatch ───────────────────────────────────────────────────────
llm_build_body() {   # MODEL EFFORT MAX_TOKENS SYSTEM_FILE TOOLS_FILE MESSAGES_FILE → JSON
    AGENT_CALL_MODEL="$1"
    case "$(agent_kind)" in anthropic) _anthropic_body "$@" ;; gemini) _gemini_body "$@" ;; *) _openai_body "$@" ;; esac
}
_llm_source() {
    if [[ -n "${AGENT_MOCK_DIR:-}" ]]; then
        local n; n=$(( $(cat "$AGENT_MOCK_DIR/.n" 2>/dev/null || echo 0) + 1 ))
        echo "$n" > "$AGENT_MOCK_DIR/.n"; cat "$AGENT_MOCK_DIR/$n.sse" 2>/dev/null; return
    fi
    case "$(agent_kind)" in anthropic) _anthropic_source "$@" ;; gemini) _gemini_source "$@" ;; *) _openai_source "$@" ;; esac
}
_llm_text_filter() { case "$(agent_kind)" in anthropic) _anthropic_text ;; gemini) _gemini_text ;; *) _openai_text ;; esac; }
llm_assemble()     { case "$(agent_kind)" in anthropic) _anthropic_assemble "$@" ;; gemini) _gemini_assemble "$@" ;; *) _openai_assemble "$@" ;; esac; }

# _llm_ok RAW → 0 when the response is a healthy stream
_llm_ok() {
    grep -q '^data: ' "$1" || return 1
    case "$(agent_kind)" in anthropic) ! grep -q '"type":"error"' "$1" ;; *) ! grep -q '"error"' "$1" ;; esac
}
# _llm_error RAW → "type<TAB>message"
_llm_error() {
    local j
    j=$(sed -n 's/^data: //p' "$1" | jq -s 'map(select(.type=="error" or .error))[0] // empty' 2>/dev/null)
    [[ -z "$j" ]] && j=$(jq -c '.' "$1" 2>/dev/null | jq -s '.[0] // empty' 2>/dev/null)
    # Gemini may return a JSON array [{"error":{…}}] for failed requests
    jq -r '(if type=="array" then .[0] else . end) | (.error // .)
           | if type=="string" then ["", .] else [((.type // .status // .code // "")|tostring), (.message // "")] end | @tsv' <<<"${j:-"{}"}" 2>/dev/null
}

# llm_assemble RAW → {"blocks":[…],"stop":"end_turn|tool_use|…","usage":{…}}
_anthropic_assemble() {
    sed -n 's/^data: //p' "$1" | jq -sc '
      reduce (.[] | select(type=="object")) as $e ({blocks:[], stop:null, usage:{}};
        if $e.type=="message_start" then .usage = ($e.message.usage // {})
        elif $e.type=="content_block_start" then
            .blocks[$e.index] = ($e.content_block | if .type=="tool_use" then . + {_json:""} else . end)
        elif $e.type=="content_block_delta" then
            ($e.delta) as $d
            | if   $d.type=="text_delta"      then .blocks[$e.index].text += $d.text
              elif $d.type=="input_json_delta" then .blocks[$e.index]._json += $d.partial_json
              elif $d.type=="thinking_delta"   then .blocks[$e.index].thinking += $d.thinking
              elif $d.type=="signature_delta"  then .blocks[$e.index].signature = $d.signature
              else . end
        elif $e.type=="message_delta" then .stop = ($e.delta.stop_reason // .stop) | .usage += ($e.usage // {})
        else . end)
      | .blocks |= map(if .type=="tool_use"
            then .input = ((._json // "") | if . == "" then {} else (try fromjson catch {}) end) | del(._json)
            else . end)'
}
