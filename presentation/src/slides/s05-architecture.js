// Interactive route map. Every edge and note below comes from docs/ARCHITECTURE.md and the module headers.
const NODES = {
  router: ['wifiguard · the starter', 590, 30, 380],
  cli: ['Type a command', 130, 170, 210], menu: ['Menu', 360, 170, 210], cc: ['Command Center', 590, 170, 210], dash: ['Live dashboard', 820, 170, 210], gui: ['Browser page', 1050, 170, 210],
  m1: ['Connection', 140, 310, 220], m2: ['Network info', 370, 310, 200], m3: ['Usage', 590, 310, 200], m5: ['Reports', 810, 310, 220], mx: ['AI and labs', 1040, 310, 220],
  common: ['Shared helpers', 400, 450, 280], ui: ['Drawing kit', 780, 450, 280],
  proc: ['Traffic counters', 150, 590, 260], sys: ['Network cards', 440, 590, 260], ip: ['Address lookup', 730, 590, 260], ping: ['Connection test', 1020, 590, 260],
};
const TIERS = [['Start', 30], ['Ways to use it', 170], ['The parts', 310], ['Shared code', 450], ['Your computer', 590]];
const CMDS = {
  '--doctor': { e: [['router', 'cli'], ['cli', 'm1'], ['m1', 'common'], ['common', 'ip'], ['common', 'ping']],
    t: 'The starter sees <code>--doctor</code> and hands it to the <b>Connection</b> part. That part asks your computer to look up addresses and test the connection, one step at a time.' },
  '--info': { e: [['router', 'cli'], ['cli', 'm2'], ['m2', 'common'], ['common', 'ip'], ['common', 'sys']],
    t: 'The <b>Network info</b> part reads the list of network cards and their addresses, then works out which one is Wi-Fi and which is a cable.' },
  '--usage': { e: [['router', 'cli'], ['cli', 'm3'], ['m3', 'common'], ['common', 'proc']],
    t: 'The <b>Usage</b> part reads the traffic counters your computer keeps for every network card: how many bytes went out and came in.' },
  '--report': { e: [['router', 'cli'], ['cli', 'm5'], ['m5', 'm1'], ['m5', 'm2'], ['m5', 'm3'], ['m5', 'ui'], ['m1', 'ip'], ['m3', 'proc']],
    t: 'The <b>Reports</b> part asks the other parts for their results and saves everything in one dated text file in the <code>reports</code> folder.' },
  '--ui': { e: [['router', 'cc'], ['cc', 'm1'], ['cc', 'm2'], ['cc', 'm3'], ['cc', 'm5'], ['cc', 'ui'], ['m3', 'proc'], ['m1', 'ping']],
    t: 'The <b>Command Center</b> finds every tool automatically, draws the screen and runs whichever tool you pick.' },
};
const BH = 62;
const edgePath = (a, b) => {
  const A = NODES[a], B = NODES[b];
  if (A[2] === B[2]) return `M${A[1]} ${A[2]} C${A[1]} ${A[2] - 52} ${B[1]} ${A[2] - 52} ${B[1]} ${B[2]}`; // same row: arc over the top
  const x1 = A[1], y1 = A[2] + BH, x2 = B[1], y2 = B[2];
  const my = (y1 + y2) / 2; return `M${x1} ${y1} C${x1} ${my} ${x2} ${my} ${x2} ${y2}`;
};

export default {
  title: 'How one command travels',
  blurb: 'Pick a command and watch which parts it uses.',
  shot: { pos: [-12, 14, 22], look: [2, 0, 0], fov: 40, shift: [0.3, 0.12] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “Pick a command on the right and watch the lit path. Everything starts at one small program, wifiguard. It hands the job to the right part, which asks your computer for the facts.”',
    'Top row: the ways you can use it. Middle: the five parts, one per team member (member 6’s extras are the last box). Bottom: your own computer, where the real facts live.',
    'Design idea in one sentence: every part can run on its own, so each member can demo their work without the others.',
    'If asked about technical words: “Traffic counters” is a file the Linux system keeps at /proc/net/dev; “Network cards” is /sys/class/net; “Address lookup” is the ip command; “Connection test” is ping.',
  ],
  html: `
    <h2 class="h2" style="position:absolute;left:120px;top:92px">How one command travels.</h2>
    <div class="arch"><svg viewBox="0 0 1180 720" role="img" aria-label="Layered architecture of WiFi Guard Pro">
      ${TIERS.map(([t, y]) => `<text class="tier" x="0" y="${y - 10}">${t}</text>`).join('')}
      <g class="edges"></g><g class="flows"></g>
      ${Object.entries(NODES).map(([k, [lab, cx, y, w]]) => `<g class="nd" data-k="${k}"><rect x="${cx - w / 2}" y="${y}" width="${w}" height="${BH}"/><text x="${cx}" y="${y + BH / 2}">${lab}</text></g>`).join('')}
    </svg></div>
    <div class="archside"><div class="chips">${Object.keys(CMDS).map(c => `<button class="btn" data-c="${c}">wifiguard ${c}</button>`).join('')}</div><p id="arch-note"></p></div>`,
  init(el, api) {
    const { gsap } = api, svg = el.querySelector('svg'), flows = svg.querySelector('.flows');
    const btns = [...el.querySelectorAll('.chips .btn')];
    const run = cmd => {
      btns.forEach(b => b.classList.toggle('on', b.dataset.c === cmd));
      const C = CMDS[cmd]; flows.innerHTML = ''; el.querySelectorAll('.nd').forEach(n => n.classList.remove('lit'));
      const lit = new Set(); C.e.forEach(([a, b]) => { lit.add(a); lit.add(b); });
      const note = el.querySelector('#arch-note'); note.innerHTML = C.t;
      gsap.fromTo(note, { opacity: 0, y: 10 }, { opacity: 1, y: 0, duration: 0.5 });
      C.e.forEach(([a, b], i) => {
        const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('d', edgePath(a, b)); p.setAttribute('class', 'flow'); flows.appendChild(p);
        const L = p.getTotalLength(); p.style.strokeDasharray = L; p.style.strokeDashoffset = L;
        gsap.to(p, { strokeDashoffset: 0, duration: api.reduced ? 0 : 0.6, delay: api.reduced ? 0 : i * 0.28, ease: 'power2.inOut' });
        gsap.delayedCall(api.reduced ? 0 : i * 0.28 + 0.35, () => { el.querySelector(`.nd[data-k=${b}]`).classList.add('lit'); });
      });
      el.querySelector(`.nd[data-k=${C.e[0][0]}]`).classList.add('lit');
      api.sound.tick();
    };
    btns.forEach(b => b.addEventListener('click', () => run(b.dataset.c)));
    this._run = run;
    // faint backbone
    const eg = svg.querySelector('.edges');
    [['router', 'cli'], ['router', 'menu'], ['router', 'cc'], ['router', 'dash'], ['router', 'gui']].forEach(([a, b]) => {
      const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('d', edgePath(a, b)); p.setAttribute('class', 'edge'); eg.appendChild(p);
    });
  },
  enter(el, api) {
    const { gsap } = api, nds = el.querySelectorAll('.nd'), tiers = el.querySelectorAll('.tier'), side = el.querySelector('.archside');
    gsap.set(nds, { opacity: 0, y: 24 }); gsap.set(tiers, { opacity: 0 }); gsap.set(side, { opacity: 0 });
    el.querySelector('.flows').innerHTML = ''; nds.forEach(n => n.classList.remove('lit'));
    el.querySelector('#arch-note').textContent = '';
    el.querySelectorAll('.chips .btn').forEach(b => b.classList.remove('on'));
    const order = ['router', 'cli', 'menu', 'cc', 'dash', 'gui', 'm1', 'm2', 'm3', 'm5', 'mx', 'common', 'ui', 'proc', 'sys', 'ip', 'ping'];
    return gsap.timeline()
      .to(tiers, { opacity: 1, duration: 0.6, stagger: 0.1 }, 0.2)
      .to(order.map(k => el.querySelector(`.nd[data-k=${k}]`)), { opacity: 1, y: 0, duration: 0.55, ease: 'power3.out', stagger: 0.05 }, 0.3)
      .to(side, { opacity: 1, duration: 0.7 }, 1.0)
      .add(() => this._run('--doctor'), 1.8);
  },
};
