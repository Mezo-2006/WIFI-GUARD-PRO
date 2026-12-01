# Installation Guide

## Requirements
| | |
|---|---|
| OS | Ubuntu 22.04 / 24.04 (any Debian-based distro, physical or VirtualBox/VMware VM) |
| Shell | Bash 4.3+ (Ubuntu ships 5.x) |
| Required | `iproute2` (ip, ss), `iputils-ping`, `gawk`/`mawk`, `coreutils` (pre-installed on Ubuntu) |
| For the menu UI | `dialog` |
| Optional | `curl` (speed test, public IP, HTTP check), `vnstat` (usage history), `network-manager`/`iw` (Wi-Fi), `libnotify-bin` (desktop alerts), `cron` (scheduler) |

## 1. Get the code
```bash
sudo apt install -y git
git clone https://github.com/Mezo-2006/WIFI-GUARD-PRO.git
cd WIFI-GUARD-PRO
```

## 2. Install
```bash
sudo ./install.sh            # installs all packages + creates the `wifiguard` command
# or, without touching packages:
sudo ./install.sh --no-deps
```
What the installer does:
1. `apt-get install dialog iputils-ping iproute2 curl vnstat cron libnotify-bin network-manager iw dnsutils`
2. `systemctl enable --now vnstat` (so usage history starts collecting)
3. `chmod +x` on every script
4. Links `/usr/local/bin/wifiguard → WIFI-GUARD-PRO/wifiguard.sh`

## 3. Run
```bash
wifiguard              # menu
wifiguard --dashboard  # live dashboard
```
No install at all? It still works: `bash wifiguard.sh`.

## VirtualBox notes
- Use **NAT** or **Bridged** networking. Bridged gives a real LAN IP, so LAN discovery finds your other devices.
- VMs usually have no Wi-Fi adapter, so the Wi-Fi panel shows "not in use". This is expected.
- To simulate an outage for the demo: `sudo ip link set enp0s3 down` (then `up` again).

## Configuration
Edit `config/wifiguard.conf`, or use **Settings** in the menu (it writes to `~/.config/wifiguard/wifiguard.conf`).

## Uninstall
```bash
sudo ./uninstall.sh          # removes command, cron jobs, stops watcher
sudo ./uninstall.sh --purge  # also deletes reports & logs
```

## Troubleshooting
| Problem | Fix |
|---|---|
| `$'\r': command not found` | The files got Windows line endings: `sudo apt install dos2unix && find . -name '*.sh' -exec dos2unix {} +` |
| Boxes/sparklines look broken | Use a UTF-8 terminal (default GNOME Terminal is fine): `export LANG=C.UTF-8` |
| Menu shows plain text | `dialog` isn't installed: `sudo apt install dialog` |
| vnStat says "no data" | Wait 5 minutes after install; check `systemctl status vnstat` |
| Top processes empty | Run with `sudo` to see other users' processes |
