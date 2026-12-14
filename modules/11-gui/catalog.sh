#!/usr/bin/env bash
# WiFi Guard Pro — GUI helper: prints the tool catalog (same list as the
# Command Center): category|args|title|description|script|needs
GUI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../04-interface/command_center.sh
source "$GUI_DIR/../04-interface/command_center.sh"
cc_catalog
