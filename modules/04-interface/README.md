# Member 4: Interface Development

| File | Purpose | Run alone |
|---|---|---|
| `menu.sh` | Dialog UI: splash gauge, main menu with item help, submenus for every module, checklist report builder, mixed-gauge doctor, tailbox live log, settings (radiolist/inputbox) | `bash menu.sh` |
| `command_center.sh` | ★ Command Center: live overview (EKG pulse, quality score, braille traffic and latency graphs), every tool by category, command palette, themes, truecolor/256-color | `bash command_center.sh [--no-intro]` · `wifiguard --ui` |
| `dashboard.sh` | ★ Full-screen live dashboard (alternate screen, flicker-free frames, sparklines, key bindings) | `bash dashboard.sh` |
| `mini.sh` | ★ One-line live status, also for tmux | `bash mini.sh` · `--watch` · `--plain` |
| `themes/*.dialogrc` | ★ Color themes: cyber, ocean, matrix, sunset | used via `DIALOGRC` |

If `dialog` is missing, `menu.sh` falls back to a plain-text menu.
