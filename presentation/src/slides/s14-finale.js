const DEMO = [
  ['wifiguard --doctor', 'Break a layer, find the root cause'],
  ['wifiguard --check', 'Ping, DNS, HTTP and the quality score'],
  ['wifiguard --info', 'IP, interfaces and their state'],
  ['wifiguard --bandwidth 30', 'Live download and upload for 30 s'],
  ['wifiguard --usage', 'Bytes sent and received'],
  ['wifiguard --report', 'Save a timestamped TXT report'],
  ['wifiguard --watch start', 'Background outage watcher'],
  ['wifiguard --ui', 'Command Center'],
  ['wifiguard --schedule add report daily', 'Automatic daily report (cron)'],
  ['bash tests/run_tests.sh', 'Run the whole test suite'],
];

export default {
  title: 'Know where it breaks',
  blurb: 'Finale and questions, with the live-demo commands.',
  shot: { pos: [0, 5, 30], look: [0, 3.2, 0], fov: 36 },
  scene: { chain: 1, labels: false, morph: 0, nodes: [0, 1, 2, 3, 4, 5, 6].map(() => 'ok'), bloom: 0.9, speed: 0.1 },
  notes: [
    '<b>Say:</b> “Fifty commands folded back into one journey, and every step is healthy. That is the idea: when the internet fails, know exactly where.”',
    'Say one sentence per member about their part, then press <b>Questions</b>. The list shows the commands for the live demo.',
    'Before the discussion with the TA: install on Ubuntu (sudo ./install.sh), run the tests, and let every member rehearse explaining their part. Without the discussion the project is graded zero.',
    'Be ready to say plainly: the core is pure Bash. The browser page, phone dashboard and AI assistant are optional extras.',
  ],
  html: `
    <div class="fin">
      <h1 class="disp"><span class="mask"><span class="a">Know where it breaks.</span></span></h1>
      <p class="lead b" style="margin-top:26px;text-align:center;max-width:none">WiFi Guard Pro · pure Bash · Ubuntu · six members</p>
      <button class="btn on" id="f-q" style="margin-top:40px">Questions</button>
    </div>
    <div class="qa" id="f-qa" role="dialog" aria-label="Questions and live demo commands">
      <h2 class="h1">Questions.</h2>
      <div class="qa-grid">${DEMO.map(([c, d]) => `<div><code>${c}</code><span>${d}</span></div>`).join('')}</div>
      <button class="btn" id="f-back" style="position:absolute;right:160px;top:116px">Back to the finale</button>
    </div>`,
  init(el, api) {
    const qa = el.querySelector('#f-qa');
    el.querySelector('#f-q').addEventListener('click', () => { qa.classList.add('on'); api.gsap.fromTo(qa.children, { opacity: 0, y: 24 }, { opacity: 1, y: 0, duration: 0.7, stagger: 0.12, ease: 'power3.out' }); api.sound.open(); });
    el.querySelector('#f-back').addEventListener('click', () => qa.classList.remove('on'));
  },
  enter(el, api) {
    const { gsap, scene } = api;
    el.querySelector('#f-qa').classList.remove('on');
    const a = el.querySelector('.a'), b = el.querySelector('.b'), q = el.querySelector('#f-q');
    gsap.set(a, { yPercent: 115 }); gsap.set([b, q], { opacity: 0, y: 18 });
    scene.resetPulse();
    scene.shot({ pos: [0, 5, 30], look: [0, 3.2, 0], fov: 36 }, 2);
    return gsap.timeline()
      .to(a, { yPercent: 0, duration: 1.6, ease: 'expo.out' }, 2.2)
      .to(b, { opacity: 1, y: 0, duration: 1, ease: 'power3.out' }, 3.2)
      .to(q, { opacity: 1, y: 0, duration: 0.9, ease: 'power3.out' }, 3.8)
      .add(() => api.sound.good(), 2.4);
  },
};
