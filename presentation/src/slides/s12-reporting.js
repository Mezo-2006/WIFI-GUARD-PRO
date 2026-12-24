import { TESTS, TEST_FILES } from '../data.js';

const pad = n => String(n).padStart(2, '0');
const stamp = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
const fstamp = d => stamp(d).replace(' ', '_').replace(/:/g, '-');

export default {
  title: 'Reports and proof',
  blurb: 'Timestamped TXT reports, and 792 offline test assertions.',
  shot: { pos: [-4, 4, 28], look: [3, 0.5, 0], fov: 38, shift: [0, 0.14] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “Member 5 makes sure nothing is lost: every check can be saved as a text file with the exact date and time. Then Member 5 tests the whole project automatically.”',
    'The left screen shows what a saved report looks like. The values are examples; the time is your computer’s clock right now. Reports are saved in the reports folder.',
    `The number is measured: running the test script on a Windows laptop gave ${TESTS.pass} passed and ${TESTS.fail} failed out of ${TESTS.pass + TESTS.fail}. The failed ones need Linux. Run the tests on Ubuntu before the discussion and update the numbers in data.js.`,
    'To schedule automatic reports: <span class="mono">wifiguard --schedule add report daily</span>. This uses cron, the scheduler built into Linux.',
  ],
  html: `
    <h2 class="h2" style="position:absolute;left:120px;top:92px;max-width:1500px">Every check leaves a <span class="m-amber">dated</span> report.</h2>
    <div class="rep term"><div class="term-h"><i></i><i></i><i></i><span class="mono" style="margin-left:6px">wifiguard --report</span><span class="simtag" style="margin-left:auto">example values · real format</span></div><div class="term-b" id="p-body"></div></div>
    <div class="tst"><div class="count" id="p-n">0</div>
      <p class="lead" style="margin-top:10px;font-size:28px;max-width:19em"><b>automatic checks</b> prove the code works.<br><span id="p-split" class="sm"></span></p>
      <div class="files t-d" id="p-files"></div>
      <p class="sm" style="margin-top:14px">Every upload to GitHub runs these checks again, automatically.</p></div>`,
  init(el, api) {
    this._lines = () => {
      const d = new Date(), t = stamp(d);
      return [
        ['t-p', '$ wifiguard --report'],
        ['', '╔══════════════════════════════════════════════════╗'],
        ['', '║  WiFi Guard Pro — Network Monitoring Report      ║'],
        ['', `║  Generated : ${t}               ║`],
        ['', '╚══════════════════════════════════════════════════╝'],
        ['t-c', `━━ Internet Connection Check  •  ${t} ━━`],
        ['t-p', '  Status: ● CONNECTED'],
        ['', '  TARGET        SENT  RECV  LOSS  AVG(ms)  JITTER'],
        ['', '  8.8.8.8          4     4    0%   14.800   0.812'],
        ['t-c', `━━ Network Information  •  ${t} ━━`],
        ['', '  enp0s3   UP    192.168.1.42/24   08:00:27:ab:cd:ef'],
        ['t-c', `━━ Network Usage  •  ${t} ━━`],
        ['', '  enp0s3   ↓ 1.00 GiB   ↑ 256.00 MiB   (since boot)'],
        ['t-w', `Saved: reports/wifiguard_report_${fstamp(d)}.txt`],
      ];
    };
  },
  enter(el, api) {
    const { gsap } = api, body = el.querySelector('#p-body'), files = el.querySelector('#p-files');
    body.innerHTML = ''; el.querySelector('#p-split').textContent = '';
    files.innerHTML = TEST_FILES.map(f => `<div>✔ test_${f}.sh</div>`).join('');
    const parts = [el.querySelector('.rep'), el.querySelector('.tst')]; gsap.set(parts, { opacity: 0 });
    const tl = gsap.timeline().to(parts, { opacity: 1, duration: 0.7, stagger: 0.15 }, 0.3);
    this._lines().forEach(([c, txt], i) => tl.add(() => { const s = document.createElement('div'); s.className = c; s.textContent = txt; s.style.whiteSpace = 'pre'; body.appendChild(s); api.sound.tick(); }, 0.9 + i * 0.28));
    tl.add(api.count(el.querySelector('#p-n'), TESTS.pass + TESTS.fail, 2.6), 1.0)
      .add(() => { el.querySelector('#p-split').textContent = `${TESTS.pass} passed on a Windows laptop. ${TESTS.fail} need Linux to run.`; }, 3.8)
      .fromTo(files, { y: 0 }, { y: 0, duration: 0.1 }, 1.0);
    // slow scroll of the test list
    tl.to(files, { scrollTop: files.scrollHeight, duration: 6, ease: 'none' }, 1.2);
    return tl;
  },
};
