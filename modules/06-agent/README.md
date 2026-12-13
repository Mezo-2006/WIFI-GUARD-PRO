# 06-agent — ★ AI Assistant ("Guard")

Two agents built on a streaming LLM API (raw `curl` + `jq`, no extra runtime). **Default: Google Gemini free tier** (`AGENT_PROVIDER="gemini"`, key from https://aistudio.google.com/apikey); `anthropic` is also supported.

| Command | What it does |
|---|---|
| `wifiguard --ai-diagnose` | Runs the 7 local Doctor checks, sends them with a 1 KB snapshot in **one streamed request**, explains the root cause in plain words and proposes fixes. Falls back to the rule-based Doctor with no key / offline. |
| `wifiguard --ask ["question"]` | Chat with Guard: it calls tools to investigate, explains, and fixes **only after you press `y`**. Commands: `/deep` `/fix` `/clear` `/help` `/quit`. |
| `wifiguard --agent-key` | Saves your API key for the current provider (`~/.config/wifiguard/agent.<provider>.key`, mode 600). `GEMINI_API_KEY` / `ANTHROPIC_API_KEY` also work. |

## Files
`llm.sh` streaming client + SSE assembler · `tools.sh` tool schemas, dispatcher, approval gate, masking ·
`snapshot.sh` parallel ~1 s network snapshot · `chat_agent.sh` tool loop + REPL · `diag_agent.sh` diagnosis · `prompts/system.md`.

## Latency without losing quality
- Default model **gemini-flash-latest** (fast); `/deep` runs one turn on **gemini-pro-latest**. (Anthropic: Haiku 5.5 low effort / Sonnet 5.5.)
- Answers **stream** token by token; tools + system prompt are the cached prefix (`cache_control`).
- A parallel snapshot (~1 s) replaces most tool calls; independent tools run concurrently; tool output is capped at 2 KB.
- `AGENT_DEBUG=1 wifiguard --ask …` prints the request time and token usage (including cache reads).

## Safety
Read-only tools run freely. **Action tools** (flush DNS, renew DHCP, restart NetworkManager, Wi-Fi radio, set DNS, change a setting,
outage watcher, report) show the exact command and wait for approval; arguments are validated (allow-listed settings, IPv4-only DNS,
no shell metacharacters). Public IPs and MAC suffixes are masked before leaving the machine unless `AGENT_SHARE_IDENTIFIERS=1`.

## Tests
`tests/test_agent.sh` — masking, tool schemas, validation, SSE parsing, request body, and a full tool loop against a recorded (mock) API (`AGENT_MOCK_DIR`).
