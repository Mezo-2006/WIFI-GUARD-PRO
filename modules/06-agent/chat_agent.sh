#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ AI Assistant : "Guard" chat agent
#  modules/06-agent/chat_agent.sh
#
#  Ask questions, get explanations, and let the agent investigate and fix
#  (every change needs your yes). Answers stream token by token.
#
#  Latency design: fast model (Gemini Flash) by default · answers are streamed ·
#  prompt prefix (tools + system) is cached · a ~2 s parallel snapshot replaces
#  most tool calls · tools run in parallel · /deep escalates one turn to Sonnet.
#
#  Usage:  bash chat_agent.sh ["question"]
#  In chat: /deep  /fix  /clear  /help  /quit
# =============================================================================
# shellcheck source=llm.sh
source "$(dirname "${BASH_SOURCE[0]}")/llm.sh"
# shellcheck source=tools.sh
source "$(dirname "${BASH_SOURCE[0]}")/tools.sh"

AGENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_MESSAGES="$WGP_STATE_DIR/chat.json"
AGENT_MAX_ROUNDS=6
AGENT_DEEP_NEXT=0
AGENT_TOOLS_FILE=""

agent_consent() {
    local f="$WGP_STATE_DIR/agent.consent"
    [[ -f "$f" || -n "${AGENT_MOCK_DIR:-}" ]] && return 0
    cat <<TXT
  ${C_BOLD}Before the assistant starts${C_RESET}
  Your questions, a network snapshot and tool results (ping times, DNS, Wi-Fi signal,
  settings) are sent to the AI provider ($AGENT_PROVIDER) to produce answers. MAC addresses are shortened
  and public IP addresses are masked unless AGENT_SHARE_IDENTIFIERS=1.
  The assistant can only change something after you approve it.
TXT
    printf '  Continue? [y/N] '; local a; read -r -n1 a; echo
    [[ "$a" =~ ^[Yy]$ ]] || return 1
    date > "$f"
}

agent_reset() { ( umask 077; echo '[]' > "$AGENT_MESSAGES" ); AGENT_FIRST=1; }

# _append_msg ROLE CONTENT_JSON → add a message to the history file
_append_msg() {
    local tmp; tmp=$(mktemp)
    jq -c --arg r "$1" --argjson c "$2" '. + [{role:$r, content:$c}]' "$AGENT_MESSAGES" > "$tmp" && mv "$tmp" "$AGENT_MESSAGES"
}

# agent_turn "user text" [effort] [max_tokens] → streams the reply, runs tools until done
agent_turn() {
    local text="$1" effort="${2:-${AGENT_EFFORT:-low}}" maxtok="${3:-${AGENT_MAX_TOKENS:-1024}}" model; model=$(agent_model)
    if ((AGENT_DEEP_NEXT)); then model=$(agent_deep_model); effort=medium; AGENT_DEEP_NEXT=0; fi
    if ((AGENT_FIRST)); then
        text="Network snapshot: $(snapshot_json | agent_redact)

$text"
        AGENT_FIRST=0
    fi
    _append_msg user "$(printf '%s' "$text" | agent_redact | jq -Rs '.')"
    [[ -s "$AGENT_TOOLS_FILE" ]] || agent_tools_json > "$AGENT_TOOLS_FILE"

    local round raw body asm stop results
    local sys="$AGENT_DIR/prompts/system.md"
    for ((round = 0; round < AGENT_MAX_ROUNDS; round++)); do
        body=$(mktemp); raw=$(mktemp)
        llm_build_body "$model" "$effort" "$maxtok" "$sys" "$AGENT_TOOLS_FILE" "$AGENT_MESSAGES" > "$body"
        printf '%s' "${C_CYAN}${C_BOLD}Guard ›${C_RESET} "
        if ! llm_stream "$body" "$raw"; then rm -f "$body" "$raw"; echo; return 1; fi
        echo
        asm=$(llm_assemble "$raw")
        [[ -n "${AGENT_DEBUG:-}" ]] && printf '%s[debug] usage %s%s\n' "$C_GRAY" "$(jq -c .usage <<<"$asm")" "$C_RESET" >&2
        rm -f "$body" "$raw"
        stop=$(jq -r '.stop // "end_turn"' <<<"$asm")
        # Keep the history valid for the next request: a tool_use is only kept when we
        # answer it (stop=tool_use), and an empty reply is not stored at all.
        local blocks
        blocks=$(jq -c --arg stop "$stop" '.blocks | map(select(.type != "tool_use" or $stop == "tool_use"))
                    | map(select(.type != "text" or (.text // "") != ""))' <<<"$asm")
        if [[ "$blocks" == "[]" ]]; then
            msg_warn "(no answer received — try again, or type /deep)"; return 0
        fi
        _append_msg assistant "$blocks"
        case "$stop" in
            tool_use)
                while IFS= read -r t; do printf '  %s⚙ %s%s\n' "$C_GRAY" "$t" "$C_RESET"; done \
                    < <(jq -r '.blocks[] | select(.type=="tool_use") | .name' <<<"$asm")
                results=$(agent_run_tools "$(jq -c .blocks <<<"$asm")")
                _append_msg user "$results" ;;
            refusal) msg_warn "The assistant declined to answer this one."; return 0 ;;
            max_tokens) msg_warn "(answer cut short — ask me to continue)"; return 0 ;;
            *) return 0 ;;
        esac
    done
    msg_warn "Stopped after $AGENT_MAX_ROUNDS tool rounds."
}

agent_help() {
    printf '  %s/deep%s  next answer uses the stronger model   %s/fix%s  apply the fix you proposed\n' "$C_BOLD" "$C_RESET" "$C_BOLD" "$C_RESET"
    printf '  %s/clear%s start over                            %s/quit%s  leave\n' "$C_BOLD" "$C_RESET" "$C_BOLD" "$C_RESET"
}

# agent_chat ["first question"] → interactive session
agent_chat() {
    agent_ready || { agent_not_ready_hint; return 1; }
    agent_consent || { msg_info "Cancelled."; return 1; }
    AGENT_TOOLS_FILE=$(mktemp); trap 'rm -f "$AGENT_TOOLS_FILE"' RETURN
    agent_reset
    log_info agent "chat session started (provider $AGENT_PROVIDER, model $(agent_model))"
    local q="${1:-}"
    printf '%s%s── Guard · your network assistant ──%s  %s(/help for commands)%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET" "$C_GRAY" "$C_RESET"
    [[ -n "$q" ]] && { printf '%syou ›%s %s\n' "$C_GREEN" "$C_RESET" "$q"; agent_turn "$q"; [[ ! -t 0 ]] && return 0; }
    while true; do
        printf '\n%syou ›%s ' "$C_GREEN" "$C_RESET"
        IFS= read -er q || break
        case "$q" in
            "")      continue ;;
            /quit|/q|/exit) break ;;
            /help)   agent_help ;;
            /clear)  agent_reset; msg_ok "Conversation cleared" ;;
            /deep)   AGENT_DEEP_NEXT=1; msg_info "Next answer uses $(agent_deep_model)" ;;
            /fix)    agent_turn "Please fix the problem you identified using the action tools, least invasive first." ;;
            *)       agent_turn "$q" ;;
        esac
    done
    log_info agent "chat session ended"
}

if wgp_is_main; then agent_chat "$*"; fi
