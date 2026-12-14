#!/usr/bin/env bash
# =============================================================================
#  WiFi Guard Pro — uninstaller
#  Removes the /usr/local/bin/wifiguard link, cron jobs and the watcher.
#  Reports and logs inside the project folder are kept unless --purge is given.
#  Usage:  sudo ./uninstall.sh [--purge]
# =============================================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL_USER="${SUDO_USER:-$USER}"

bash "$ROOT/modules/01-connectivity/outage_watch.sh" stop 2>/dev/null
if [[ "$REAL_USER" != root ]]; then
    sudo -u "$REAL_USER" bash "$ROOT/modules/10-webdash/webdash.sh" stop 2>/dev/null
    sudo -u "$REAL_USER" bash "$ROOT/modules/11-gui/gui.sh" stop >/dev/null 2>&1
else
    bash "$ROOT/modules/10-webdash/webdash.sh" stop 2>/dev/null
    bash "$ROOT/modules/11-gui/gui.sh" stop >/dev/null 2>&1
fi
if [[ "$REAL_USER" != root ]]; then
    sudo -u "$REAL_USER" bash "$ROOT/modules/05-reporting/scheduler.sh" remove all 2>/dev/null
else
    bash "$ROOT/modules/05-reporting/scheduler.sh" remove all 2>/dev/null
fi
rm -f /usr/local/bin/wifiguard && echo "✔ Removed /usr/local/bin/wifiguard"

if [[ "${1:-}" == "--purge" ]]; then
    rm -rf "$ROOT"/reports/*.txt "$ROOT"/logs/*.log* "$ROOT"/logs/*.csv
    echo "✔ Deleted reports and logs"
    REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
    rm -f "${REAL_HOME:-$HOME}"/.config/wifiguard/agent*.key "${REAL_HOME:-$HOME}"/.local/state/wifiguard/chat.json
    echo "✔ Deleted saved AI keys and chat history"
fi
echo "WiFi Guard Pro uninstalled. (System packages were left installed.)"
