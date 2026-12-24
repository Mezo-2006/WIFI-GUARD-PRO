import { LAYERS } from '../data.js';

const STEP_NAMES = LAYERS.map(l => l.name);

export default {
  title: 'Network Doctor',
  blurb: 'Break any layer. The Doctor finds the first one that fails.',
  shot: { pos: [3, 9, 35], look: [0.5, 0.6, 0], fov: 40, shift: [-0.21, 0.12] },
  scene: { chain: 1, labels: true, orbit: true, clickable: true, fault: null },
  notes: [
    '<b>Say:</b> “When the internet fails, the Network Doctor checks seven steps in the order your data travels: cable or Wi-Fi, your address, the way out, the router, the internet, website names, web pages. The first step that fails is the real problem.”',
    '<b>Do:</b> click a step in the 3D scene, or press a button like “Router frozen”. The glowing signal stops at the broken step and the panel explains the problem and the fix. Drag to rotate the scene.',
    'The messages and fixes are the exact words the real tool prints. The failure itself is a simulation, so it works without a real network.',
    'Steps after the broken one are greyed out: they fail too, but only because of the first problem.',
    'Optional live demo: turn your network card off, run <span class="mono">wifiguard --doctor</span>, turn it back on.',
  ],
  html: `
    <div class="doc-l">
      <h2 class="h1">Break it.</h2>
      <p class="lead" style="margin-top:22px;max-width:15em">Click any step, in the 3D scene or the buttons. The Doctor finds what is wrong and how to fix it.</p>
    </div>
    <div class="cuts" id="d-cuts"></div>
    <div class="doc-panel term"><div class="term-h"><i></i><i></i><i></i><span class="mono" style="margin-left:6px">wifiguard --doctor</span><span style="margin-left:auto" class="simtag">example · real messages from the tool</span></div>
      <div class="term-b" style="padding:14px 24px 22px"><ul class="doc-steps" id="d-steps"></ul><div class="diag" id="d-diag"></div></div></div>`,
  init(el, api) {
    const steps = el.querySelector('#d-steps'), diag = el.querySelector('#d-diag'), cuts = el.querySelector('#d-cuts');
    cuts.innerHTML = `<button class="btn on" data-i="-1">Everything works</button>` + LAYERS.map((l, i) => `<button class="btn bad" data-i="${i}">${l.cut}</button>`).join('');
    const render = (b, animate) => {
      const prev = this._b; this._b = b;
      steps.innerHTML = LAYERS.map((l, i) => {
        const cls = b < 0 || i < b ? 'pass' : i === b ? 'fail' : 'skip';
        const mark = cls === 'pass' ? '✔' : '✘';
        const dt = cls === 'pass' ? l.pass : cls === 'fail' ? l.fail : l.fail;
        const fixline = cls === 'fail' ? `<span class="dt" style="color:var(--amber)">fix: ${l.fix}</span>` : '';
        return `<li class="${cls}"><span class="st">${mark}</span><button class="nm" data-i="${i}" style="pointer-events:auto;cursor:pointer;background:none;border:0;font:inherit;color:inherit;text-align:left"><span class="mono t-d" style="font-size:18px">[${i + 1}/7]</span> ${STEP_NAMES[i]}</button><span class="dt" style="${cls === 'skip' ? 'opacity:.45' : cls === 'pass' ? 'color:var(--mist)' : 'color:var(--coral)'}">${cls === 'pass' ? 'PASS  ' : 'FAIL  '}${dt}</span>${fixline}</li>`;
      }).join('');
      steps.querySelectorAll('.nm').forEach(n => n.addEventListener('click', () => api.sound && select(+n.dataset.i)));
      if (b < 0) diag.innerHTML = `<b class="t-p">All steps healthy — your network is in great shape!</b>`;
      else diag.innerHTML = `<b class="t-f">Problem found:</b> ${LAYERS[b].say}<br><b style="color:var(--blue)">Suggested fix:</b> ${LAYERS[b].fix}`;
      cuts.querySelectorAll('.btn').forEach(x => x.classList.toggle('on', +x.dataset.i === b));
      if (animate) api.gsap.fromTo(steps.children, { opacity: 0, x: 14 }, { opacity: 1, x: 0, duration: 0.35, stagger: 0.04 });
      if (b !== prev && animate) b < 0 ? api.sound.good() : api.sound.bad();
    };
    const select = i => { const b = this._b === i ? -1 : i; api.scene.fault(b < 0 ? null : b); render(b, true); };
    cuts.querySelectorAll('.btn').forEach(x => x.addEventListener('click', () => { const i = +x.dataset.i; api.scene.fault(i < 0 ? null : i); render(i, true); }));
    this._render = render; this._select = select;
  },
  enter(el, api) {
    const { gsap, scene } = api;
    scene.nodeClickable(true, i => this._select(i));
    scene.fault(null); this._render(-1, false);
    const panel = el.querySelector('.doc-panel'), l = el.querySelector('.doc-l'), cuts = el.querySelector('.cuts');
    gsap.set([panel, l, cuts], { opacity: 0 });
    return gsap.timeline()
      .fromTo(l, { x: -40 }, { opacity: 1, x: 0, duration: 1, ease: 'power3.out' }, 0.4)
      .fromTo(panel, { x: 60 }, { opacity: 1, x: 0, duration: 1, ease: 'power3.out' }, 0.6)
      .to(cuts, { opacity: 1, duration: 0.8 }, 1.1);
  },
};
