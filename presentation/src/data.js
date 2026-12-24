// Facts used by the presentation. Everything here was read from the repository
// (diagnose.sh, connectivity.sh, quota.sh, command_center.sh, tests/, docs/). Nothing is invented.

// ── EDIT HERE: put the real names and IDs of the five members ────────────────
export const MEMBERS = [
  { n: 1, name: 'Member 1', role: 'Internet connection', folder: '01-connectivity',
    spec: ['Check connectivity with ping', 'Show Connected / Disconnected', 'Detect failures'],
    extras: ['Quality score 0–100', 'Network Doctor', 'Speed test', 'Outage watcher', 'DNS benchmark', 'Bufferbloat test', 'ARP gateway guard'],
    files: ['connectivity.sh', 'diagnose.sh', 'outage_watch.sh', 'speedtest.sh', 'dns_benchmark.sh', 'bufferbloat.sh', 'arp_guard.sh'] },
  { n: 2, name: 'Member 2', role: 'Network information', folder: '02-netinfo',
    spec: ['Show the IP address', 'Identify network interfaces', 'Check interface status'],
    extras: ['Wi-Fi analyzer', 'Public IP and ISP', 'LAN device scan', 'Security audit', 'Subnet calculator', 'Duplicate-IP check', 'Network change watcher'],
    files: ['netinfo.sh', 'wifi.sh', 'public_ip.sh', 'lan_scan.sh', 'security_audit.sh', 'subnet.sh', 'ip_conflict.sh', 'netwatch.sh'] },
  { n: 3, name: 'Member 3', role: 'Usage monitoring', folder: '03-usage',
    spec: ['Data sent and received', 'Basic usage statistics', 'vnStat if needed'],
    extras: ['Live bandwidth sparklines', 'Monthly data cap', 'Usage per app', 'Anomaly forecast', 'Usage heatmap', 'Link health'],
    files: ['usage.sh', 'bandwidth.sh', 'vnstat_stats.sh', 'quota.sh', 'app_usage.sh', 'anomaly.sh', 'heatmap.sh', 'chatter.sh', 'link_health.sh'] },
  { n: 4, name: 'Member 4', role: 'Interface', folder: '04-interface',
    spec: ['Interactive Dialog menu', 'Display network information', 'Connect the monitoring scripts'],
    extras: ['Command Center', 'Live dashboard', '4 colour themes', 'Mini status line'],
    files: ['menu.sh', 'command_center.sh', 'dashboard.sh', 'mini.sh', 'themes/'] },
  { n: 5, name: 'Member 5', role: 'Reporting and documentation', folder: '05-reporting',
    spec: ['Save results in TXT files', 'Record date and time', 'Test the whole system', 'Documentation'],
    extras: ['CSV history and trends', 'Log rotation', 'Cron scheduler', 'Weekly digest', 'CI with ShellCheck'],
    files: ['report.sh', 'logger.sh', 'history.sh', 'scheduler.sh', 'digest.sh'] },
  // Member 6: inferred from the repo (modules 06-11 are not part of the five spec roles). Edit role and names to match reality.
  { n: 6, name: 'Member 6', role: 'AI, labs and browser GUI', folder: '06 to 11', branch: 'extras', spec: [],
    extras: ['AI diagnosis and chat agent', 'LAN radar and traceroute view', 'Wi-Fi spectrum and heatmap', 'Bufferbloat and DNS race', 'Phone dashboard', 'Browser GUI'],
    files: ['06-agent/', '07-visuals/', '08-wifitools/', '09-speedlab/', '10-webdash/', '11-gui/'] },
];

// The 7 layers the Network Doctor walks, in order (DOCTOR_STEPS in diagnose.sh).
// `fail` / `fix` are the exact strings diagnose.sh prints.  ifc=enp0s3, gw=192.168.1.1 are example values.
export const LAYERS = [
  { name: 'Cable / Wi-Fi', say: 'Your computer is not connected to any network. Check the cable or the Wi-Fi switch.', pass: 'enp0s3 is UP',
    fail: 'enp0s3 is DOWN', fix: 'sudo ip link set enp0s3 up', cut: 'Pull the cable' },
  { name: 'Your address', say: 'You are connected, but the router never gave you an address.', pass: '192.168.1.42/24',
    fail: 'No IPv4 address on enp0s3', fix: 'Request DHCP: sudo dhclient enp0s3  (or reconnect Wi-Fi)', cut: 'DHCP lease lost' },
  { name: 'Way out', say: 'Your computer does not know which way leads to the internet.', pass: '192.168.1.1',
    fail: 'No default route', fix: 'Reconnect the network or: sudo ip route add default via <router-ip>', cut: 'Route removed' },
  { name: 'Router', say: 'The router is not answering. Restart it or move closer to it.', pass: 'Router 192.168.1.1 answers',
    fail: 'Router 192.168.1.1 not responding', fix: 'Restart the router / move closer to the access point', cut: 'Router frozen' },
  { name: 'Internet', say: 'Your router works, but your internet provider is not letting you out.', pass: '8.8.8.8 reachable',
    fail: 'No public IP reachable', fix: 'ISP outage or router WAN down — check router lights / call ISP', cut: 'ISP outage' },
  { name: 'Website names', say: 'The internet works, but website names cannot be turned into addresses.', pass: 'google.com → 142.250.74.14',
    fail: 'Cannot resolve google.com', fix: 'Use public DNS: set 1.1.1.1 / 8.8.8.8 in network settings', cut: 'DNS server dead' },
  { name: 'Web pages', say: 'Web pages are blocked by a firewall, a proxy or a login page.', pass: 'HTTP 204 — no captive portal',
    fail: 'HTTP failed (code 000)', fix: 'Firewall/proxy blocking web traffic? Check proxy settings', cut: 'Proxy blocks web' },
];

export const CAT_NAMES = { conn: 'Connection', net: 'Network', usage: 'Usage', reports: 'Reports', ai: 'AI assistant', labs: 'Labs', classic: 'Interfaces' };
export const CAT_COLORS = { conn: '#ffb547', net: '#7fb2ff', usage: '#4fd6a5', reports: '#c9a8ff', ai: '#ff8fb1', labs: '#5fe0f0', classic: '#e8e2c8' };

// Real fixture lines from tests/fixtures/ip_link.txt (`ip -o link show`)
export const IP_LINK = [
  { raw: '2: enp0s3: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP mode DEFAULT group default qlen 1000\\    link/ether 08:00:27:ab:cd:ef brd ff:ff:ff:ff:ff:ff',
    name: 'enp0s3', state: 'UP', mtu: '1500', mac: '08:00:27:ab:cd:ef', hint: 'Wired and healthy: state UP.' },
  { raw: '3: wlp2s0: <NO-CARRIER,BROADCAST,MULTICAST,UP> mtu 1500 qdisc noqueue state DOWN mode DORMANT group default qlen 1000\\    link/ether 3c:22:fb:11:22:33 brd ff:ff:ff:ff:ff:ff',
    name: 'wlp2s0', state: 'DOWN', mtu: '1500', mac: '3c:22:fb:11:22:33', hint: 'NO-CARRIER in the flags: Wi-Fi is on, but not joined to any network.' },
  { raw: '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN mode DEFAULT group default qlen 1000\\    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00',
    name: 'lo', state: 'UP', mtu: '65536', mac: '00:00:00:00:00:00', hint: 'The kernel says state UNKNOWN, so the parser falls back to the UP flag in <...>.' },
];

export const SOURCES = [
  ['Interfaces, state, MAC, MTU', 'ip -o link show', 'kernel netlink'],
  ['IP addresses', 'ip -4 -o addr show', 'kernel netlink'],
  ['Wired or Wi-Fi', '/sys/class/net/&lt;if&gt;/wireless', 'sysfs'],
  ['Bytes sent and received', '/proc/net/dev', 'procfs'],
  ['Default gateway', 'ip route show default', 'routing table'],
  ['Neighbours on the LAN', 'ip neigh show', 'ARP table'],
  ['Who owns a connection', 'ss -tunp', 'sockets and processes'],
];

export const TEST_FILES = ['agent', 'anomaly', 'apps', 'arpguard', 'audit', 'bufferbloat', 'chatter', 'command_center', 'connectivity', 'digest',
  'dnsbench', 'gui', 'gui_chat', 'health', 'heatmap', 'ipconflict', 'lanscan', 'lib', 'mini', 'netinfo', 'netwatch', 'reporting', 'speedlab',
  'subnet', 'usage', 'visuals', 'watcher', 'webdash', 'wifitools'];
// Measured on the dev machine (Windows, Git Bash): 770 passed, 22 failed (Linux-only checks).
export const TESTS = { pass: 770, fail: 22, files: TEST_FILES.length };

// WGP-FEATURE lines found by `grep -rh "WGP-FEATURE:" modules | sort`
export const FEATURE_LINES = [
  ['--anomaly', 'Usage spikes and end-of-cycle forecast'], ['--apps', 'Data used per app (live TCP sockets)'],
  ['--arpguard', 'Gateway guard (ARP spoofing check)'], ['--audit', 'Security audit (Wi-Fi, router, open ports)'],
  ['--bufferbloat', 'Bufferbloat test (latency under load)'], ['--chatter', 'Background traffic while idle'],
  ['--digest', 'Health digest for the last 7 days'], ['--dnsbench', 'DNS benchmark (find the fastest resolver)'],
  ['--health', 'Link health (errors, drops, likely cause)'], ['--ipconflict', 'Duplicate IP check'],
  ['--mini', 'Mini one-line status'], ['--netwatch', 'Network change watcher'],
  ['--subnet', 'Subnet calculator'], ['--usage-heatmap', 'Usage heatmap by hour and weekday'],
];

export const fmtBytes = b => {
  const u = ['B', 'KiB', 'MiB', 'GiB']; let i = 0; let x = b;
  while (x >= 1024 && i < 3) { x /= 1024; i++; }
  return `${x.toFixed(i ? 1 : 0)} ${u[i]}`;
};

// quality_score and score_grade from modules/01-connectivity/connectivity.sh
export function qualityScore(lat, loss, jit, limited) {
  if (loss >= 100) return { s: 0, pl: 0, pj: 0, pp: 0 };
  let s = 100, pl = 0, pj = 0, pp = 0;
  if (lat > 20) { pl = Math.min(40, (lat - 20) / 4); s -= pl; }
  pj = Math.min(20, jit); s -= pj;
  pp = Math.min(40, loss * 4); s -= pp;
  s = Math.max(0, s);
  if (limited) s /= 2;
  return { s: Math.floor(s + 0.5), pl, pj, pp };
}
export const grade = s => (s >= 95 ? 'A+' : s >= 85 ? 'A' : s >= 70 ? 'B' : s >= 55 ? 'C' : s >= 40 ? 'D' : 'F');
