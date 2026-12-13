#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — ★ AI Assistant : diagnostic agent
#  modules/06-agent/diag_agent.sh
#
#  1. runs the seven local Network Doctor checks (no AI, ~3 s)
#  2. sends the results + snapshot in ONE streamed request
#  3. explains the root cause in plain words and proposes fixes
#     (each fix is an action tool that asks your approval)
#  4. drops into the chat so you can ask follow-ups
#  Works offline / without a key: falls back to the rule-based Doctor.
#
#  Usage:  bash diag_agent.sh
# =============================================================================
# shellcheck source=chat_agent.sh
source "$(dirname "${BASH_SOURCE[0]}")/chat_agent.sh"

ai_diagnose() {
    if ! agent_ready; then
        agent_not_ready_hint; msg_info "Showing the built-in rule-based diagnosis instead:"; doctor_show; return 0
    fi
    agent_consent || { msg_info "Cancelled."; return 1; }
    AGENT_TOOLS_FILE=$(mktemp); trap 'rm -f "$AGENT_TOOLS_FILE"' RETURN
    agent_reset
    msg_info "Checking the 7 network layers…"
    local doc; doc=$(doctor_raw | agent_redact)
    local prompt="Diagnose my network. These are the local Network Doctor results (N|layer|RESULT|detail|fix):
$doc

Say in one line whether the network is healthy. If not, name the root cause (the first failing layer), explain it simply, and propose the least invasive fix by calling the matching action tool. If everything passes but something looks off in the snapshot (latency, loss, weak Wi-Fi), say what and why."
    log_info agent "AI diagnosis started"
    agent_turn "$prompt" medium 1200 || return 1
    [[ -t 0 ]] || return 0
    printf '\n%sAsk a follow-up, or press Enter to finish.%s\n' "$C_GRAY" "$C_RESET"
    local q
    while printf '\n%syou ›%s ' "$C_GREEN" "$C_RESET"; IFS= read -er q && [[ -n "$q" ]]; do
        case "$q" in /quit|/q) break ;; /deep) AGENT_DEEP_NEXT=1; continue ;; /fix) q="Please fix the problem using the action tools." ;; esac
        agent_turn "$q"
    done
}

if wgp_is_main; then ai_diagnose; fi
