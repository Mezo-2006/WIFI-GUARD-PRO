#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — installer (Ubuntu / Debian)
#  • Installs dependencies with apt
#  • Enables the vnStat service
#  • Makes scripts executable and links `wifiguard` into /usr/local/bin
#  Usage:  sudo ./install.sh [--no-deps]
# =============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
G=$'\e[38;5;84m'; Y=$'\e[38;5;221m'; R=$'\e[38;5;203m'; C=$'\e[38;5;87m'; B=$'\e[1m'; N=$'\e[0m'

step() { printf '%s➜%s %s\n' "$C" "$N" "$*"; }
ok()   { printf '%s✔%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%s⚠%s %s\n' "$Y" "$N" "$*"; }

printf '%s%s\n  WiFi Guard Pro — Installer\n%s\n' "$B" "$C" "$N"

if [[ $EUID -ne 0 ]]; then
    printf '%s✘%s Please run as root: sudo ./install.sh\n' "$R" "$N"; exit 1
fi

DEPS=(dialog iputils-ping iproute2 curl vnstat cron libnotify-bin network-manager iw dnsutils jq traceroute qrencode python3)

if [[ "${1:-}" != "--no-deps" ]]; then
    if command -v apt-get >/dev/null; then
        step "Updating package lists…"
        apt-get update -qq
        step "Installing: ${DEPS[*]}"
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${DEPS[@]}" >/dev/null \
            || warn "Some optional packages failed to install — the core tool still works."
        ok "Dependencies installed"
    else
        warn "apt-get not found — install manually: ${DEPS[*]}"
    fi
fi

if command -v systemctl >/dev/null && command -v vnstat >/dev/null; then
    systemctl enable --now vnstat >/dev/null 2>&1 && ok "vnStat service enabled (collects usage history)" \
        || warn "Could not enable vnstat service"
fi

step "Setting permissions…"
find "$ROOT" -name '*.sh' -exec chmod +x {} +
REAL_USER="${SUDO_USER:-root}"
mkdir -p "$ROOT/reports" "$ROOT/logs"
chown -R "$REAL_USER":"$REAL_USER" "$ROOT/reports" "$ROOT/logs" 2>/dev/null || true
ok "Scripts are executable"

ln -sf "$ROOT/wifiguard.sh" /usr/local/bin/wifiguard
ok "Command installed: ${B}wifiguard${N}  →  $ROOT/wifiguard.sh"

echo
printf '%sDone!%s Try:\n' "$G$B" "$N"
printf '  %swifiguard%s              interactive menu\n' "$B" "$N"
printf '  %swifiguard --dashboard%s  live dashboard\n' "$B" "$N"
printf '  %swifiguard --doctor%s     diagnose the network\n' "$B" "$N"
printf '  %swifiguard --help%s       all options\n' "$B" "$N"
