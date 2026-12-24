import { qualityScore, grade } from '../data.js';

const R = 330, C = 2 * Math.PI * R;
const gradeColor = g => ({ 'A+': '#4fd6a5', A: '#4fd6a5', B: '#9ad86a', C: '#ffb547', D: '#ff8f5c', F: '#ff5c5c' })[g];

export default {
  title: 'How good is your connection?',
  blurb: 'One score from 0 to 100, built from three measurements.',
  shot: { pos: [-14, 3, 30], look: [-8, 0.5, 0], fov: 40, shift: [-0.3, 0] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “To grade a connection we measure three things: how long a reply takes, how much that time jumps around, and how many messages get lost. We turn them into one score from 0 to 100.”',
    '<b>Do:</b> drag the three sliders or press an example. The big number and the three red bars use the same formula as the real program.',
    'Rules: replies slower than 20 ms start costing points (up to 40). Jumpiness costs up to 20. Each 1% of lost messages costs 4 points (up to 40). Total loss is always 0.',
    'Grades: 95 and up is A+, then A (85), B (70), C (55), D (40), and F below that. If you must log in to a Wi-Fi page first, the score is halved.',
    'The first example is a real test result stored in the project: 14.8 ms, 0.8 ms jumpiness, no lost messages.',
  ],
  html: `
    <div class="gauge">
      <svg viewBox="0 0 780 780" aria-hidden="true">
        <circle cx="390" cy="390" r="${R}" fill="none" stroke="#1b2a4a" stroke-width="2"/>
        <g id="g-ticks"></g>
        <circle id="g-arc" cx="390" cy="390" r="${R}" fill="none" stroke-width="14" stroke-linecap="butt" transform="rotate(-90 390 390)" stroke-dasharray="${C}" stroke-dashoffset="${C}"/>
      </svg>
      <div class="num"><b id="g-n">0</b><span id="g-g">A+</span></div>
    </div>
    <div class="score-r">
      <h2 class="h2">How good is your connection?</h2>
      <div class="slider"><label for="r-lat">Reply time <output id="o-lat"></output></label><input id="r-lat" type="range" min="1" max="200" step="0.1"></div>
      <div class="slider"><label for="r-jit">Jumpiness <output id="o-jit"></output></label><input id="r-jit" type="range" min="0" max="40" step="0.1"></div>
      <div class="slider"><label for="r-loss">Lost messages <output id="o-loss"></output></label><input id="r-loss" type="range" min="0" max="25" step="0.5"></div>
      <div class="wf" id="wf"></div>
      <div style="display:flex;gap:10px;margin-top:20px;flex-wrap:wrap" id="presets"></div>
      <div class="score-code" style="font-family:var(--sans);font-size:21px">Start at 100. Slow replies, jumpy replies and lost messages each take points away.</div>
    </div>`,
  init(el, api) {
    const $ = s => el.querySelector(s);
    const lat = $('#r-lat'), jit = $('#r-jit'), loss = $('#r-loss');
    let lim = false, shown = 0;
    const ticks = $('#g-ticks');
    for (let i = 0; i <= 20; i++) {
      const a = (i / 20) * 2 * Math.PI - Math.PI / 2, r1 = R + 24, r2 = R + (i % 5 === 0 ? 46 : 34);
      ticks.insertAdjacentHTML('beforeend', `<line x1="${390 + Math.cos(a) * r1}" y1="${390 + Math.sin(a) * r1}" x2="${390 + Math.cos(a) * r2}" y2="${390 + Math.sin(a) * r2}" stroke="#2a3c66" stroke-width="2"/>`);
    }
    const presets = [['Healthy example', 14.8, 0.812, 0], ['Busy café Wi-Fi', 68, 11, 2], ['Weak signal', 120, 22, 6], ['Cable pulled', 200, 40, 25]];
    $('#presets').innerHTML = presets.map((p, i) => `<button class="btn" data-p="${i}" style="font-size:19px;padding:12px 16px">${p[0]}</button>`).join('') + `<button class="btn" id="lim" style="font-size:19px;padding:12px 16px" aria-pressed="false">Needs a login page</button>`;
    const upd = () => {
      const L = +lat.value, J = +jit.value, P = +loss.value; const q = qualityScore(L, P, J, lim); const g = grade(q.s);
      $('#o-lat').textContent = `${L.toFixed(1)} ms`; $('#o-jit').textContent = `${J.toFixed(1)} ms`; $('#o-loss').textContent = `${P.toFixed(1)} %`;
      const col = gradeColor(g);
      api.gsap.to($('#g-arc'), { strokeDashoffset: C * (1 - q.s / 100), stroke: col, duration: 0.5, ease: 'power3.out', overwrite: true });
      api.gsap.to({ v: shown }, { v: q.s, duration: 0.5, onUpdate() { $('#g-n').textContent = Math.round(this.targets()[0].v); } }); shown = q.s;
      $('#g-g').textContent = `grade ${g}${lim ? ' · halved' : ''}`; $('#g-g').style.color = col;
      $('#wf').innerHTML = [['Slow replies', q.pl, 40], ['Jumpy replies', q.pj, 20], ['Lost messages', q.pp, 40]].map(([n, v, m]) => `<div class="r"><span>${n}</span><span class="bar"><i style="width:${(v / m) * 100}%"></i></span><span>−${v.toFixed(1)}</span></div>`).join('');
    };
    [lat, jit, loss].forEach(i => i.addEventListener('input', upd));
    el.querySelectorAll('[data-p]').forEach(b => b.addEventListener('click', () => { const p = presets[+b.dataset.p]; lat.value = p[1]; jit.value = p[2]; loss.value = p[3]; upd(); api.sound.tick(); }));
    $('#lim').addEventListener('click', e => { lim = !lim; e.currentTarget.classList.toggle('on', lim); e.currentTarget.setAttribute('aria-pressed', lim); upd(); });
    this._upd = upd; this._set = () => { lat.value = 14.8; jit.value = 0.812; loss.value = 0; lim = false; $('#lim').classList.remove('on'); shown = 0; upd(); };
  },
  enter(el, api) {
    const { gsap } = api;
    this._set();
    const parts = [el.querySelector('.gauge'), ...el.querySelector('.score-r').children];
    gsap.set(parts, { opacity: 0 });
    return gsap.timeline()
      .fromTo(el.querySelector('.gauge'), { scale: 0.92, opacity: 0 }, { scale: 1, opacity: 1, duration: 1.3, ease: 'expo.out' }, 0.3)
      .fromTo(el.querySelector('.score-r').children, { opacity: 0, x: 40 }, { opacity: 1, x: 0, duration: 0.7, ease: 'power3.out', stagger: 0.1 }, 0.6);
  },
};
