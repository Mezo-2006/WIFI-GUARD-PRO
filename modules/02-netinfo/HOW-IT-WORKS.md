# How Member 2's code works

For the oral discussion with the TA. Read time: about 10 minutes. Each section says what the script shows,
which Linux commands and files it reads, the idea behind it, and questions you may get.

## Design rules (apply to every script)
- **Functions only run under `wgp_is_main`.** A script runs its `case` block only when you execute it directly.
  When another script `source`s it, nothing runs, so the functions can be reused and tested.
- **Parsers are pure.** A parser such as `parse_ip_link` reads text from stdin and prints text. It calls no
  system command, so the tests feed it fixture files and compare the output.
- **`*_kv` and `*_show`.** `*_kv` prints `key=value` lines for other scripts (reports, the menu). `*_show`
  prints a formatted view for humans.
- **A missing tool prints a hint.** If `arping`, `nmcli` or `ss` is missing, the script says what to install.
  It never crashes.

## netinfo.sh: IP address, interfaces, status
**Shows:** hostname, primary interface, IPv4/IPv6, DHCP or static (with lease time left), gateway, DNS, and a
table of all interfaces with type, state, MAC, MTU, speed and IPv4.

**Reads:**
- `ip -o link show`: one line per interface. `parse_ip_link` pulls out name, state, MTU and MAC.
- `ip -4 -o addr show dev IFACE`: the address. The word `dynamic` means DHCP gave it. `valid_lft` is the
  seconds left on the lease (`forever` means static).
- `/sys/class/net/<if>/`: `wireless` or `phy80211` means Wi-Fi, `bridge` means bridge, `device` means a real
  card, `speed` gives Mb/s. `iface_type` uses this.
- `resolvectl dns` or `/etc/resolv.conf` for DNS. `ip route` (through `default_iface`, `default_gateway`) for the gateway.

**Concept:** The kernel keeps every network interface as an object. `ip` asks the kernel through netlink, and
`/sys` (sysfs) shows the same objects as files. Operstate is the kernel's view of the link: `UP` has a link,
`DOWN` is switched off, `LOWERLAYERDOWN` (shown as `NO-LINK`) means the interface is on but the device
under it has no link, for example a cable that is unplugged. Container interfaces (veth, br-, docker, virbr,
vnet) are hidden by default because they hide the real ones. `--all` shows them.

**TA questions**
- *How do you know DHCP gave the address?* The address line from `ip addr` has the `dynamic` flag and a
  finite `valid_lft`. A static address has `valid_lft forever`. Strictly, `dynamic` only means "this address
  has a time limit". In practice that time limit comes from a DHCP lease, which is why we label it DHCP.
- *What is the difference between DOWN and NO-LINK?* DOWN: the interface is switched off. NO-LINK: it is on,
  but nothing is connected below it.
- *What is a MAC address and what is the MTU?* The MAC is the hardware address on the local link. The MTU is the
  largest packet the interface sends without splitting it (usually 1500 bytes).

## wifi.sh: Wi-Fi details
**Shows:** SSID, signal in % and bars, channel, frequency, bitrate, security; `--scan` lists nearby networks
and the most crowded channel.

**Reads:** `nmcli -t dev wifi` first, then `iw dev IFACE link`, then `/proc/net/wireless`. `dbm_to_pct`
turns dBm into a percentage (-90 dBm = 0 %, -30 dBm = 100 %).

**Concept:** Signal strength is measured in dBm, a negative logarithmic scale. Closer to 0 is stronger.
Wi-Fi networks on the same channel share airtime, so a crowded channel is slower. If no wireless interface exists
(wired PC, VM), the script says so and exits normally.

**TA questions**
- *Why three tools?* Not every machine has NetworkManager. The script falls back to what exists.
- *What does -60 dBm mean?* A good signal: about 50 % on this script's scale.

## public_ip.sh: public IP and ISP
**Shows:** the address the internet sees, ISP, city, country, timezone.

**Reads:** an HTTPS `curl` call to a lookup service. It tries ipinfo.io first, then ipwho.is, then
api.ipify.org (IP only), each with a short timeout, and stops at the first good answer. The result is cached
for 10 minutes as one small JSON file in the state directory, and the output shows which service answered.
`json_field` extracts values with `sed`.

**Concept:** Your device has a private address (like 192.168.x.x). The router uses NAT to share one public
address for the whole network. The only way to learn the public one is to ask a server outside. This sends a
request out of your network, which is why the Privacy Engineer owns this file. The cache avoids rate limits.

**TA questions**
- *Why is the public IP different from the local IP?* NAT on the router.
- *What happens offline?* `curl` fails and the script prints a warning.
- *Why three services?* ipinfo.io does not answer on some networks (it timed out on ours). With a fallback
  the feature still works. Only a plain HTTPS request leaves the machine; each service sees our public IP
  because that is where the request comes from.

## lan_scan.sh: devices on the network and open ports
**Shows:** every device found on the local subnet (IP, MAC, state, hostname) with the router and "NEW" marks,
then the ports listening on this machine.

**Reads:**
- `subnet_calc` for the first and last host of the real subnet. If the subnet has more than 1024 hosts, only
  the /24 around this device is scanned.
- `ping -c 1 -W 1` against every address, 64 at a time in the background.
- `ip neigh show`: the neighbour table. `parse_neigh` keeps IPv4 lines that have a MAC (`lladdr`) and lie
  inside the subnet.
- `getent hosts IP` for hostnames. `ss -tuln` for listening ports.
- A known-devices file in the state directory. The first scan only saves the baseline. Later scans mark unknown MACs as NEW.

**Concept:** **ARP** (Address Resolution Protocol) maps an IP address to a MAC address on the local network.
When your machine pings an IP, it first asks "who has this IP?" and the owner answers with its MAC. The kernel
stores the answers in the **neighbour table**. So a ping sweep fills the table, and reading it lists the
live devices. `ss` reads the kernel's socket table: `-t` TCP, `-u` UDP, `-l` listening, `-n` numbers
instead of names.

**TA questions**
- *Why ping first, then read `ip neigh`?* The table only holds devices we recently talked to. The ping makes
  every live device answer ARP.
- *Why not flag everything as NEW on the first run?* With no baseline every device is unknown. We save them
  quietly and flag only later arrivals.
- *Why scan only your own network?* Scanning others can be illegal and looks like an attack.

## security_audit.sh: three safety checks
**Shows:** PASS, WARN or FAIL for Wi-Fi encryption, router identity, and services exposed to the network.

**Reads:** `wifi_kv` for the security type. `ip neigh` for the router's MAC (`gateway_mac`). `ss -tulnH` for
ports that are not bound to 127.0.0.1 or ::1 (`exposed_ports`). The first router MAC is stored per network;
`check_baseline` compares later visits to it.

**Concept:** **ARP spoofing**: ARP has no authentication, so an attacker can claim "I am the router" and
receive your traffic (man-in-the-middle). A changed router MAC is a warning sign, or a router was just replaced.
`--trust` clears the saved MAC for that second case. WPA2/WPA3 are fine, WPA alone warns, WEP or open fails.
A service listening on `0.0.0.0` can be reached from other machines, one on `127.0.0.1` cannot.

**TA questions**
- *Is a WARN proof of an attack?* No. It is a hint to check.
- *What is ARP spoofing?* See above: forged ARP answers that put the attacker between you and the router.

## subnet.sh: subnet calculator
**Shows:** netmask, network, broadcast, first and last host, usable hosts, and the address, mask and network
in binary. Works on the primary interface or on a CIDR you give.

**Reads:** nothing from the system when you give a CIDR. Without one it takes the address of the primary
interface. `subnet_calc` is pure Bash arithmetic.

**Concept:** An IPv4 address is a 32-bit number. A prefix like `/20` says the first 20 bits name the network
and the other 12 bits name the host. The netmask is 20 ones followed by 12 zeros. A bitwise AND of the address and the mask
gives the network address. Setting all host bits to 1 gives the broadcast address. Usable hosts =
2^(host bits) - 2, because the network and broadcast addresses cannot be given to devices.

**Worked example: 192.168.81.171/20**

| Step | Value |
|---|---|
| Netmask | `11111111.11111111.11110000.00000000` = 255.255.240.0 |
| Address | `11000000.10101000.01010001.10101011` = 192.168.81.171 |
| Address AND mask | `11000000.10101000.01010000.00000000` = **192.168.80.0** (network) |
| Network OR host bits (all 1) | `11000000.10101000.01011111.11111111` = **192.168.95.255** (broadcast) |
| Host bits | 32 - 20 = 12, so 2^12 - 2 = **4094** usable hosts |
| Host range | 192.168.80.1 to 192.168.95.254 |

Only the third octet changes: 81 = `01010001`; the mask keeps the top 4 bits (`0101`), so the AND gives `01010000` = 80.

**TA questions**
- *Why minus 2?* The first address names the network, the last is the broadcast.
- *Why is /32 or /31 special?* /32 is one host. /31 is a two-address link with no broadcast, so the script handles them separately.
- *How does Bash do this?* `<<` shifts octets into one 32-bit number, `&` and `|` combine bits.

## ip_conflict.sh: is someone else using my IP?
**Shows:** the result of an active check and a passive check, with the MACs involved.

**Reads:**
- Active: `arping -D -c 2 -w 3 -I IFACE IP`. It needs root and the `iputils-arping` package (Ubuntu's
  `arping` may be a different program, so `arping_flavor` checks). Without them the script prints a hint and skips.
- Passive: `ip neigh show`. `neigh_claims_ip` looks for our IP with a MAC that is not ours.

**Concept:** **Duplicate Address Detection**: before using an address, a device broadcasts an ARP probe for it. If
anyone answers, the address is taken. Two devices with one IP make connections drop at random, because
replies go to whichever one answered last. The passive check needs no root but only sees devices
we have already talked to.

**TA questions**
- *Why does arping need root?* It sends raw Ethernet frames, which needs a privileged socket.
- *When does a conflict happen?* A static IP inside the DHCP pool, or two static devices with the same address.

## netwatch.sh: live network events
**Shows:** timestamped lines when a link goes up or down, an interface appears or disappears, an IP is gained or lost,
or the default route is added or removed. Ends with an event count. Default 60 s, `--for N`, `--for 0` until Ctrl+C.

**Reads:** `ip monitor link address route`. `parse_monitor_line` turns each raw line into `KIND|TEXT`.
The `LOWER_UP` flag in `<...>` means a real link (carrier). `UP` without `LOWER_UP` means no carrier.
A line starting with `Deleted` means removal. When a default route is deleted, the script asks
`ip route show default` whether another one is still there. NetworkManager often adds a temporary second default route
while reconnecting and then deletes it, so that case is shown as "replaced", not "no path to the internet".

**Concept:** **Netlink** is a socket between the kernel and user programs. `ip monitor` subscribes to it, so the
kernel pushes an event the moment something changes. That is **event-driven**, not polling, so it uses
almost no CPU and misses nothing. The script reads the output with `read -t 1`, so it can check the time limit every
second. A `trap` on SIGINT/SIGTERM stops the loop. Then the script kills the `ip monitor` child process (so it does not
become an orphan) and prints the summary.

**TA questions**
- *Why not loop with `ip addr` every second?* It wastes CPU and can miss a change between two checks.
- *What is a signal and why the trap?* Ctrl+C sends SIGINT. Without a trap the script would die and leave `ip monitor` running.
- *How do you tell "cable unplugged" from "interface switched off"?* Unplugged keeps the `UP` flag and loses `LOWER_UP`. Switched off loses `UP`.
