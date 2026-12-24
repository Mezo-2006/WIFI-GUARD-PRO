import catalog from '../catalog.json';

const ROWS = [
  ['Check the internet connection', 'Shows Connected or Disconnected and detects failures', '--check'],
  ['Show network information', 'IP address, interface name, interface status', '--info'],
  ['Monitor network usage', 'Data sent and received, basic statistics', '--usage'],
  ['Save network reports', 'TXT files, with the date and time of every operation', '--report'],
  ['A menu you can click through', 'Built with the Dialog program', '--menu'],
];

export default {
  title: 'The spec, and what we built',
  blurb: 'Four required features grew into a catalog of fifty tools.',
  shot: { pos: [0, 4, 50], look: [0, 0, 0], fov: 40, shift: [0.3, -0.2] },
  scene: { chain: 1, labels: false, pulse: true },
  notes: [
    '<b>Say:</b> “The course asked for four main features and a menu. We built all of them first, then kept going.”',
    'On the right is the command you type for each required feature. Every one works on its own.',
    `The number 50 is real: it is how many commands our Command Center lists (${catalog.length}), counted by running the program. The README still says 49.`,
    'The next slides show each group of tools in plain words.',
  ],
  html: `
    <div class="big-pair" style="margin-left:0;position:absolute;left:120px;top:84px">
      <div><div class="n" id="n4">0</div><p class="l">main features the course asked for</p></div>
      <div><div class="n m-amber" id="n50">0</div><p class="l">commands you can run</p></div>
    </div>
    <div class="ledger" style="position:absolute;left:120px;top:520px">
      ${ROWS.map(r => `<div class="row"><span class="tick">✔</span><div>${r[0]}<small>${r[1]}</small></div><span class="f">wifiguard ${r[2]}</span></div>`).join('')}
    </div>`,
  enter(el, api) {
    const { gsap } = api, rows = el.querySelectorAll('.row'), ticks = el.querySelectorAll('.tick');
    gsap.set(rows, { opacity: 0, x: -30 }); gsap.set(ticks, { opacity: 0 });
    el.querySelector('#n4').textContent = '0'; el.querySelector('#n50').textContent = '0';
    const tl = gsap.timeline();
    tl.add(api.count(el.querySelector('#n4'), 4, 1.0), 0.3)
      .add(api.count(el.querySelector('#n50'), catalog.length, 2.4, v => Math.round(v)), 0.9)
      .to(rows, { opacity: 1, x: 0, duration: 0.7, ease: 'power3.out', stagger: 0.14 }, 1.0)
      .to(ticks, { opacity: 1, duration: 0.3, stagger: 0.14 }, 1.6);
    return tl;
  },
};
