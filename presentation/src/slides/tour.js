// One slide per tool group: every tool in plain words, while the 3D constellation highlights that group.
import { CAT_COLORS } from '../data.js';

export const TOURS = {
  conn: { head: 'Is the internet working?', lead: 'Tools that test, measure and watch your connection.', rows: [
    ['Full connection check', 'Tests several servers and gives your connection a grade from A+ to F.', '--check'],
    ['Quick check', 'One fast test: are you online right now?', '--quick'],
    ['Network Doctor', 'Finds the exact step that is broken and tells you how to fix it.', '--doctor'],
    ['Speed test', 'Measures your real download and upload speed.', '--speed'],
    ['Outage watcher', 'Runs in the background, notices every drop and alerts you.', '--watch start'],
    ['Slowdown test', 'Checks if your connection gets slow while something downloads.', '--bufferbloat'],
    ['Fastest DNS finder', 'Finds the quickest “address book” for website names.', '--dnsbench'],
    ['Router guard', 'Warns if another device is pretending to be your router.', '--arpguard'],
  ], notes: ['<b>Say:</b> “This group answers one question: is the internet working, and if not, why?”',
    'Eight tools cover 11 commands, because the outage watcher has four modes: start, stop, status and live.',
    'Next two slides go deeper on the two stars of this group: the Network Doctor and the quality score.'] },
  net: { head: 'What is on my network?', lead: 'Tools that show your address, your devices and your risks.', rows: [
    ['Network information', 'Your address, network card, Wi-Fi name and signal, and your public address.', '--info'],
    ['Find devices', 'Lists every device on your network and flags new ones.', '--lan'],
    ['Duplicate address check', 'Checks that nobody else is using your address.', '--ipconflict'],
    ['Change watcher', 'Shows live when your connection or address changes.', '--netwatch'],
    ['Security check', 'Looks for weak spots in your Wi-Fi, router and open ports.', '--audit'],
    ['Subnet calculator', 'Works out the size and range of a network.', '--subnet'],
  ], notes: ['<b>Say:</b> “These tools answer: who and what is on my network?”',
    'This is member 2’s part. The spec asked for three things: IP address, interface name and interface status. <span class="mono">--info</span> does all three, plus Wi-Fi and public address.',
    'A “network interface” is just the network card or Wi-Fi adapter of your computer.'] },
  usage: { head: 'Where is my data going?', lead: 'Tools that count and explain your internet use.', rows: [
    ['Data used', 'How much you sent and received, and progress towards your monthly cap.', '--usage'],
    ['Live speed graph', 'Watch download and upload move in real time.', '--bandwidth 30'],
    ['Long-term history', 'Daily and monthly totals, using the vnStat program.', '--vnstat'],
    ['Data per program', 'Which programs are using your connection right now.', '--apps'],
    ['Spikes and forecast', 'Spots sudden jumps and predicts if you will pass your cap.', '--anomaly'],
    ['Idle traffic', 'What your computer sends when you are doing nothing.', '--chatter'],
    ['Usage heatmap', 'Which hours and weekdays you use the most.', '--usage-heatmap'],
    ['Link health', 'Counts errors and lost data and names the likely cause.', '--health'],
  ], notes: ['<b>Say:</b> “These tools answer: how much data did I use, and what used it?”',
    'This is member 3’s part. The spec asked for data sent and received plus basic statistics, with vnStat optional.'] },
  reports: { head: 'Keep a record.', lead: 'Every result can be saved, browsed and automated.', rows: [
    ['Save a report', 'Runs the checks and saves a TXT file with the date and time.', '--report'],
    ['History and trends', 'Every past result in one table, with trend lines.', '--history'],
    ['Activity log', 'Every action the tool took, with its time.', '--log 40'],
    ['Scheduled jobs', 'Automatic daily checks and reports, using the cron scheduler.', '--schedule list'],
    ['Weekly digest', 'A summary of the last seven days.', '--digest'],
  ], notes: ['<b>Say:</b> “Everything the tool does can be saved as a dated text file, so you can prove what happened and when.”',
    'This is member 5’s part. The spec asked for TXT files, the date and time of each operation, and simple reports.'] },
  ai: { head: 'Ask for help.', lead: 'An assistant that explains problems in plain words.', rows: [
    ['AI diagnosis', 'Collects a snapshot of your network, explains the problem and proposes fixes you approve.', '--ai-diagnose'],
    ['Chat with Guard', 'Ask questions about your connection and get answers.', '--ask'],
    ['AI key setup', 'Saves the key the assistant needs to connect to its AI service.', '--agent-key'],
  ], notes: ['<b>Say:</b> “This part is optional. It needs internet and a key from an AI provider. Nothing changes on your computer unless you approve it.”',
    'It is an extra beyond the spec. Names and addresses are masked before anything is sent.'] },
  labs: { head: 'Experiments and showpieces.', lead: 'Visual and creative tools beyond the basics.', rows: [
    ['LAN radar', 'An animated radar of every device around you.', '--radar'],
    ['Route tracer', 'Draws the path to a website and shows where it slows down.', '--trace'],
    ['Network weather', 'Your connection as a weather forecast.', '--weather'],
    ['Wi-Fi channel advisor', 'Finds the least crowded Wi-Fi channel.', '--spectrum'],
    ['Wi-Fi signal map', 'Walk around your home and find the dead zones.', '--heatmap'],
    ['Guest QR code', 'Guests scan it to join your Wi-Fi.', '--qr'],
    ['Bufferbloat grade', 'Grades how your connection copes while it is busy.', '--bloat'],
    ['DNS race', 'Races public DNS servers and crowns the fastest.', '--dns-race'],
    ['Phone dashboard', 'A live status page you open from your phone.', '--web start'],
  ], notes: ['<b>Say:</b> “These are the showpieces: things you can demonstrate and that make the project fun to use.”',
    'Nine tools cover 13 commands: the radar has a demo mode, the spectrum has a live mode, and the phone dashboard has start, stop and status.',
    'Some need a small extra program (traceroute, dig, qrencode, curl, python3). If it is missing, the tool shows how to install it instead of crashing.'] },
};

export function makeTour(cat, n) {
  const T = TOURS[cat], col = CAT_COLORS[cat];
  return {
    title: T.head.replace(/\.$/, '').replace(/\?$/, '?'),
    blurb: T.lead,
    shot: { pos: [0, 9, 27], look: [3, 0, 0], fov: 42, shift: [0.3, 0.02] },
    scene: { chain: 0, orbit: true, morph: 1, pulse: false, face: cat },
    notes: T.notes,
    html: `
      <div style="position:absolute;left:0;top:0;width:1440px;height:1080px;background:linear-gradient(90deg,rgba(4,7,15,.94) 0,rgba(4,7,15,.9) 65%,rgba(4,7,15,0) 100%)"></div>
      <div style="position:absolute;left:120px;top:92px;width:1130px">
        <h2 class="h1" style="font-size:96px">${T.head}</h2>
        <p class="lead" style="margin-top:14px;font-size:30px">${T.lead}</p>
        <div class="trows" style="margin-top:26px">${T.rows.map(r => `<div class="trow" style="--c:${col}"><b>${r[0]}</b><span>${r[1]}</span><code>wifiguard ${r[2]}</code></div>`).join('')}</div>
      </div>
      <div class="sm" style="position:absolute;right:120px;bottom:140px;text-align:right">Drag to rotate · each dot is one command</div>`,
    enter(el, api) {
      const { gsap } = api, head = el.querySelector('h2'), lead = el.querySelector('.lead'), rows = el.querySelectorAll('.trow');
      gsap.set([head, lead], { opacity: 0, y: 24 }); gsap.set(rows, { opacity: 0, x: -30 });
      return gsap.timeline().to(head, { opacity: 1, y: 0, duration: 0.9, ease: 'power3.out' }, 1.0).to(lead, { opacity: 1, y: 0, duration: 0.8, ease: 'power3.out' }, 1.3)
        .to(rows, { opacity: 1, x: 0, duration: 0.55, ease: 'power3.out', stagger: 0.09 }, 1.7);
    },
  };
}
