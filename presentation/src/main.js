// Presentation engine: slide state, camera shots, transitions, HUD, overview, notes, timer,
// autoplay, presenter window, URL navigation, swipe, fullscreen, sound, reduced motion.
import './styles.css';
import gsap from 'gsap';
import { createScene } from './scene.js';
import { sound } from './audio.js';
import { SLIDES } from './slides/index.js';

const $ = (s, r = document) => r.querySelector(s);
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
const isPresenter = new URLSearchParams(location.search).has('presenter');
const N = SLIDES.length;

const ICON = {
  prev: '<path d="M15 5l-7 7 7 7"/>', next: '<path d="M9 5l7 7-7 7"/>',
  grid: '<rect x="4" y="4" width="6" height="6"/><rect x="14" y="4" width="6" height="6"/><rect x="4" y="14" width="6" height="6"/><rect x="14" y="14" width="6" height="6"/>',
  notes: '<path d="M5 4h14v16H5z"/><path d="M8 9h8M8 13h8M8 17h5"/>',
  timer: '<circle cx="12" cy="13" r="7"/><path d="M12 9v4l3 2M9 3h6"/>',
  play: '<path d="M7 5l12 7-12 7z"/>', pause: '<path d="M8 5v14M16 5v14"/>',
  restart: '<path d="M4 12a8 8 0 1 0 3-6.2M4 4v5h5"/>',
  sound: '<path d="M4 10v4h4l5 4V6L8 10z"/><path d="M16 9a4 4 0 0 1 0 6M18.5 6.5a8 8 0 0 1 0 11"/>',
  full: '<path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/>',
  present: '<rect x="3" y="4" width="18" height="12"/><path d="M8 20h8M12 16v4"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.4-1 .9-1 1.7M12 17h.01"/>',
};
const svg = k => `<svg viewBox="0 0 24 24" aria-hidden="true">${ICON[k]}</svg>`;

const state = { i: -1, started: false, paused: false, autoplay: false, t0: 0, elapsed: 0, dwell: 0, busy: false, intro: null };
let scene = null, stage, scale = 1, presenterWin = null, tl = null;

if (isPresenter) initPresenter(); else initMain();

/* ════════════════════════════ main window ════════════════════════════ */
function initMain() {
  stage = $('#stage');
  const labels = $('#labels');
  scene = createScene($('#gl'), labels, { reduced });
  if (!scene) document.body.classList.add('no-gl');

  const api = {
    gsap, scene: scene || nullScene(), sound, reduced, $,
    get scale() { return scale; },
    rel(el, root) { const a = el.getBoundingClientRect(), b = root.getBoundingClientRect(); return { x: (a.left - b.left) / scale, y: (a.top - b.top) / scale, w: a.width / scale, h: a.height / scale }; },
    type(el, text, dur) { const o = { n: 0 }; return gsap.to(o, { n: text.length, duration: reduced ? 0 : dur, ease: 'none', onUpdate: () => { el.textContent = text.slice(0, Math.round(o.n)); } }); },
    count(el, to, dur, fmt = v => Math.round(v)) { const o = { v: 0 }; return gsap.to(o, { v: to, duration: reduced ? 0 : dur, ease: 'power2.out', onUpdate: () => { el.textContent = fmt(o.v); } }); },
    toast, go: i => goTo(i), next: () => goTo(state.i + 1), prev: () => goTo(state.i - 1), intro: false,
    get paused() { return state.paused; },
  };
  window.__wgp = { api, state, goTo };

  // build slides
  SLIDES.forEach((s, i) => {
    const el = document.createElement('section');
    el.className = `slide ${s.cls || ''}`; el.id = `s${i + 1}`; el.setAttribute('aria-label', s.title);
    el.innerHTML = s.html; stage.appendChild(el); s.el = el;
  });
  buildHud(); buildOverview(); buildHelp();
  fit(); window.addEventListener('resize', fit);

  // gate
  const gate = $('#gate');
  const begin = (withIntro) => {
    if (state.started) return; state.started = true;
    sound.open(); gate.style.transition = 'opacity .9s'; gate.style.opacity = 0;
    setTimeout(() => gate.classList.add('gone'), 900);
    state.t0 = performance.now(); tickTimer();
    const n = parseInt((location.hash.match(/\d+/) || [1])[0], 10) - 1;
    const first = Math.min(Math.max(n, 0), N - 1);
    api.intro = withIntro && first === 0 && !reduced;
    goTo(first, { first: true });
  };
  $('#start').addEventListener('click', () => begin(true));
  $('#skip').addEventListener('click', () => begin(false));
  $('#start').focus();

  bindInput();
  window.addEventListener('message', e => {
    const m = e.data; if (!m || m.src !== 'wgp-presenter') return;
    if (m.cmd === 'next') goTo(state.i + 1); else if (m.cmd === 'prev') goTo(state.i - 1); else if (m.cmd === 'goto') goTo(m.i);
    else if (m.cmd === 'hello') sendPresenter();
  });
  window.addEventListener('hashchange', () => { const n = parseInt((location.hash.match(/\d+/) || [0])[0], 10) - 1; if (state.started && n >= 0 && n < N && n !== state.i) goTo(n); });
  window.__wgpApi = api; window.__wgpScene = scene;
  scene && scene.chainOpacity(0, 0);
  // idle scene behind the gate: very dim chain so the dark isn't empty
  scene && scene.shot({ pos: [-2, 9, 40], look: [0, 0, 0], fov: 40 }, 0);
}

function nullScene() { return new Proxy({}, { get: () => () => {} }); }

function fit() {
  const w = innerWidth, h = innerHeight;
  scale = Math.min(w / 1920, h / 1080);
  stage.style.transform = `translate(${(w - 1920 * scale) / 2}px,${(h - 1080 * scale) / 2}px) scale(${scale})`;
}

/* ═════════════════════════════ navigation ═════════════════════════════ */
function applyScene(s) {
  const c = Object.assign({ chain: 1, labels: false, orbit: false, clickable: false, pulse: true, fault: null, morph: 0, nodes: null, bloom: 0.62, speed: 0.085, cb: null, face: null, robot: false }, s.scene || {});
  const sc = window.__wgpApi.scene;
  sc.shot(s.shot, state.first ? 0.01 : 2.0);
  sc.chainOpacity(c.chain, 1.2); sc.labels(c.labels); sc.orbitEnabled(c.orbit);
  sc.nodeClickable(c.clickable, c.cb); sc.pulseVisible(c.pulse ? 1 : 0);
  sc.setNodeStates(c.nodes); sc.pulse({ speed: c.speed }); sc.fault(c.fault); if (c.fault === null) sc.pulse({ speed: c.speed });
  sc.morph(c.morph, 2.6); sc.exposure(c.bloom, 1.2); sc.focusCategory(c.face); sc.faceCategory(c.face); sc.onTool(null); sc.robot(!!c.robot); if (!c.robot) { sc.robotWave(false); sc.robotMood('#4fd6a5'); }
}

function goTo(i, opt = {}) {
  if (!state.started) return;
  i = Math.max(0, Math.min(N - 1, i));
  if (i === state.i && !opt.restart) return;
  const api = window.__wgpApi, prev = state.i >= 0 ? SLIDES[state.i] : null, s = SLIDES[i];
  const dir = i > state.i ? 1 : -1;
  if (tl) { tl.progress(1); tl = null; }
  if (state.intro) { state.intro.progress(1); state.intro = null; }
  state.first = !!opt.first; state.i = i; state.dwell = performance.now();
  if (!opt.restart && !opt.first) { dir > 0 ? sound.next() : sound.prev(); }
  history.replaceState(null, '', `#/${i + 1}`);

  const swap = () => {
    if (prev && prev !== s) { prev.leave && prev.leave(prev.el, api); prev.el.classList.remove('on'); }
    s.el.classList.add('on'); gsap.set(s.el, { opacity: 1, filter: 'none', y: 0, clearProps: 'transform' });
    if (!s.inited) { s.inited = true; s.init && s.init(s.el, api); }
    applyScene(s);
    api.intro = api.intro && i === 0;
    const t = s.enter && s.enter(s.el, api);
    if (t && api.intro) { state.intro = t; showSkip(t); }
    api.intro = false;
  };
  if (prev && !opt.restart && !reduced && prev !== s) {
    tl = gsap.timeline({ onComplete: () => { tl = null; } })
      .to(prev.el, { opacity: 0, filter: 'blur(14px)', y: -26 * dir, duration: 0.42, ease: 'power2.in' })
      .add(swap);
  } else { if (opt.restart && s.leave) s.leave(s.el, api); swap(); }
  updateHud(); sendPresenter();
}

function showSkip(t) {
  let b = $('#skip-intro');
  if (!b) { b = document.createElement('button'); b.id = 'skip-intro'; b.className = 'gate-skip'; b.textContent = 'Skip intro'; b.style.cssText = 'position:fixed;right:28px;bottom:70px;z-index:30'; document.body.appendChild(b); }
  b.style.display = 'block'; b.onclick = () => { t.progress(1); };
  t.eventCallback('onComplete', () => { b.style.display = 'none'; state.intro = null; });
}

/* ═════════════════════════════════ HUD ═════════════════════════════════ */
function buildHud() {
  const bar = $('#hud-bar');
  SLIDES.forEach((s, i) => {
    const b = document.createElement('button'); b.setAttribute('role', 'tab'); b.setAttribute('aria-label', `Slide ${i + 1}: ${s.title}`); b.title = `${i + 1}. ${s.title}`;
    b.addEventListener('click', () => goTo(i)); bar.appendChild(b);
  });
  const defs = [
    ['prev', 'Previous (←)', () => goTo(state.i - 1)], ['next', 'Next (→ or Space)', () => goTo(state.i + 1)],
    ['grid', 'Overview (O)', toggleOverview], ['notes', 'Notes (N)', toggleNotes], ['timer', 'Timer (T)', toggleTimer],
    ['play', 'Autoplay (A)', toggleAuto], ['pause', 'Pause (K)', togglePause], ['restart', 'Restart this slide (R)', () => goTo(state.i, { restart: true })],
    ['sound', 'Sound (M)', toggleSound], ['present', 'Presenter window (P)', openPresenter], ['full', 'Fullscreen (F)', toggleFull], ['help', 'Shortcuts (?)', toggleHelp],
  ];
  const box = $('#hud-btns');
  defs.forEach(([k, label, fn]) => {
    const b = document.createElement('button'); b.type = 'button'; b.dataset.k = k; b.title = label; b.setAttribute('aria-label', label);
    if (['notes', 'timer', 'play', 'pause', 'sound'].includes(k)) b.setAttribute('aria-pressed', 'false');
    b.innerHTML = svg(k); b.addEventListener('click', e => { fn(); e.currentTarget.blur(); }); box.appendChild(b);
  });
  // hide HUD when idle
  let idle; const hud = $('#hud');
  const wake = () => { hud.classList.remove('hide'); document.body.classList.remove('cursor-hide'); clearTimeout(idle); idle = setTimeout(() => { if (!hud.matches(':hover,:focus-within')) { hud.classList.add('hide'); if (state.started) document.body.classList.add('cursor-hide'); } }, 2800); };
  ['pointermove', 'pointerdown', 'keydown'].forEach(ev => window.addEventListener(ev, wake)); wake();
}
const press = (k, on) => { const b = $(`#hud-btns [data-k=${k}]`); b && b.setAttribute('aria-pressed', on); };
function updateHud() {
  const s = SLIDES[state.i];
  $('#hud-count').textContent = `${String(state.i + 1).padStart(2, '0')}/${String(N).padStart(2, '0')}`;
  $('#hud-title').textContent = s.title;
  [...$('#hud-bar').children].forEach((b, i) => { b.className = i < state.i ? 'done' : i === state.i ? 'cur' : ''; b.setAttribute('aria-selected', i === state.i); });
  $('#notes-body').innerHTML = (s.notes || []).map(p => `<p>${p}</p>`).join('');
  document.title = `${s.title} · WiFi Guard Pro`;
  [...$('#overview').children].forEach((b, i) => b.classList.toggle('cur', i === state.i));
}
function toast(m) { const t = $('#toast'); t.textContent = m; t.classList.add('show'); clearTimeout(toast.h); toast.h = setTimeout(() => t.classList.remove('show'), 1500); }

function buildOverview() {
  const o = $('#overview');
  SLIDES.forEach((s, i) => {
    const b = document.createElement('button');
    b.innerHTML = `<span class="on0">${String(i + 1).padStart(2, '0')}</span><span><span class="on1">${s.title}</span><div class="on2">${s.blurb || ''}</div></span>`;
    b.addEventListener('click', () => { o.hidden = true; goTo(i); }); o.appendChild(b);
  });
}
function toggleOverview() { const o = $('#overview'); o.hidden = !o.hidden; if (!o.hidden) $('button.cur', o)?.focus(); }
function toggleNotes() { const n = $('#notes'); n.hidden = !n.hidden; press('notes', !n.hidden); }
function toggleTimer() { const t = $('#timer'); t.hidden = !t.hidden; press('timer', !t.hidden); }
function togglePause() { state.paused = !state.paused; window.__wgpApi.scene.pause(state.paused); gsap.globalTimeline.paused(state.paused); press('pause', state.paused); toast(state.paused ? 'Paused' : 'Resumed'); if (!state.paused) state.t0 = performance.now() - state.elapsed; }
function toggleAuto() { state.autoplay = !state.autoplay; state.dwell = performance.now(); press('play', state.autoplay); toast(state.autoplay ? 'Autoplay on (28 s per slide)' : 'Autoplay off'); }
function toggleSound() { const on = sound.toggle(); press('sound', on); toast(on ? 'Sound on' : 'Sound off'); }
function toggleFull() { document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen?.().catch(() => toast('Fullscreen blocked by the browser')); }
function toggleHelp() { const h = $('#help'); h.hidden = !h.hidden; }
function buildHelp() {
  const rows = [['→ ↓ Space PgDn', 'Next slide'], ['← ↑ PgUp', 'Previous slide'], ['Home / End', 'First / last slide'], ['O', 'Overview'], ['N', 'Notes'], ['P', 'Presenter window'],
    ['F', 'Fullscreen'], ['T', 'Timer'], ['K', 'Pause / resume'], ['A', 'Autoplay'], ['R', 'Restart slide animation'], ['M', 'Sound on/off'], ['1 – 9', 'Jump to slide'], ['Esc', 'Close panels']];
  $('#help').innerHTML = `<div><h3>Shortcuts</h3>${rows.map(([k, d]) => `<kbd>${k}</kbd><span>${d}</span>`).join('')}</div>`;
  $('#help').hidden = true; $('#help').addEventListener('click', toggleHelp);
}

function tickTimer() {
  if (!state.paused) state.elapsed = performance.now() - state.t0;
  const s = Math.floor(state.elapsed / 1000), t = $('#timer');
  t.textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  if (state.autoplay && !state.paused && !state.intro && performance.now() - state.dwell > 28000 && state.i < N - 1) goTo(state.i + 1);
  if (win) win.postMessage({ src: 'wgp-main', type: 'time', s }, '*');
  setTimeout(tickTimer, 500);
}
let win = null;

/* ═════════════════════════════════ input ═════════════════════════════════ */
function bindInput() {
  window.addEventListener('keydown', e => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const tag = e.target.tagName;
    if (['INPUT', 'SELECT', 'TEXTAREA'].includes(tag)) { if (e.key === 'Escape') e.target.blur(); return; }
    const k = e.key;
    if (!state.started) { if (k === 'Enter' || k === ' ') { /* button handles it */ } return; }
    if (state.intro && ['ArrowRight', ' ', 'Enter', 'Escape'].includes(k)) { state.intro.progress(1); e.preventDefault(); return; }
    if (tag === 'BUTTON' && (k === ' ' || k === 'Enter')) return;
    const close = () => { let c = false; ['#overview', '#help'].forEach(s => { if (!$(s).hidden) { $(s).hidden = true; c = true; } }); if (!$('#notes').hidden) { toggleNotes(); c = true; } return c; };
    switch (k) {
      case 'ArrowRight': case 'ArrowDown': case 'PageDown': case ' ': goTo(state.i + 1); break;
      case 'ArrowLeft': case 'ArrowUp': case 'PageUp': case 'Backspace': goTo(state.i - 1); break;
      case 'Home': goTo(0); break; case 'End': goTo(N - 1); break;
      case 'o': case 'O': case 'g': toggleOverview(); break; case 'n': case 'N': toggleNotes(); break;
      case 't': case 'T': toggleTimer(); break; case 'f': case 'F': toggleFull(); break;
      case 'a': case 'A': toggleAuto(); break; case 'k': case 'K': togglePause(); break;
      case 'r': case 'R': goTo(state.i, { restart: true }); break; case 'm': case 'M': toggleSound(); break;
      case 'p': case 'P': openPresenter(); break; case '?': case 'h': toggleHelp(); break;
      case 'Escape': close(); break;
      default: if (/^[1-9]$/.test(k)) goTo(+k - 1); else return;
    }
    e.preventDefault();
  });
  // touch swipe
  let sx = 0, sy = 0, st = 0, ok = false;
  window.addEventListener('pointerdown', e => { if (e.pointerType !== 'touch') return; ok = !(e.target.closest('input,button,canvas,#overview,#notes')); sx = e.clientX; sy = e.clientY; st = Date.now(); });
  window.addEventListener('pointerup', e => {
    if (e.pointerType !== 'touch' || !ok) return; const dx = e.clientX - sx, dy = e.clientY - sy;
    if (Math.abs(dx) > 70 && Math.abs(dx) > Math.abs(dy) * 1.5 && Date.now() - st < 700) goTo(state.i + (dx < 0 ? 1 : -1));
  });
}

/* ═══════════════════════ presenter window (and its own mode) ═══════════════════════ */
function openPresenter() {
  if (win && !win.closed) { win.focus(); return; }
  win = window.open(`${location.href.split('#')[0].split('?')[0]}?presenter`, 'wgp-presenter', 'width=1100,height=760');
  if (!win) { toast('Allow pop-ups to open the presenter window'); return; }
  presenterWin = win; setTimeout(sendPresenter, 800);
}
function sendPresenter() {
  if (!win || win.closed) return;
  win.postMessage({ src: 'wgp-main', type: 'state', i: state.i, n: N, titles: SLIDES.map(s => s.title), notes: SLIDES.map(s => s.notes || []) }, '*');
}
function initPresenter() {
  document.title = 'Presenter · WiFi Guard Pro';
  document.body.innerHTML = '';
  const st = document.createElement('style');
  st.textContent = `body{overflow:auto;padding:30px 38px;background:#04070f;display:block}
  .p{display:grid;grid-template-columns:1fr 340px;gap:34px;height:calc(100vh - 60px)}
  .p h1{font:400 56px/1 var(--serif);margin:6px 0 20px}.p .k{font:500 14px/1 var(--mono);color:var(--amber)}
  .p .n{font:400 25px/1.55 var(--sans);color:var(--ice);overflow:auto}.p .n p{margin-bottom:.8em}
  .p aside{border-left:1px solid var(--line);padding-left:28px;display:flex;flex-direction:column;gap:22px}
  .p .tm{font:400 90px/1 var(--serif)}.p .nx{font:400 30px/1.15 var(--serif);color:var(--mist)}.p .row{display:flex;gap:10px}`;
  document.head.appendChild(st);
  const root = document.createElement('div'); root.className = 'p'; document.body.appendChild(root);
  let d = null; const send = (cmd, i) => (window.opener || window).postMessage({ src: 'wgp-presenter', cmd, i }, '*');
  const draw = () => {
    if (!d) { root.innerHTML = '<div class="n">Waiting for the presentation window…<br>Click “Start presentation” there.</div>'; return; }
    const nx = d.titles[d.i + 1];
    root.innerHTML = `<main><div class="k">SLIDE ${d.i + 1} OF ${d.n}</div><h1>${d.titles[d.i]}</h1><div class="n">${(d.notes[d.i] || []).map(p => `<p>${p}</p>`).join('')}</div></main>
    <aside><div><div class="k">ELAPSED</div><div class="tm" id="tm">${tm}</div></div><div><div class="k">NEXT</div><div class="nx">${nx || 'End of the presentation'}</div></div>
    <div class="row"><button class="btn" id="pp">← Back</button><button class="btn on" id="pn">Next →</button></div></aside>`;
    $('#pp').onclick = () => send('prev'); $('#pn').onclick = () => send('next');
  };
  let tm = '00:00';
  window.addEventListener('message', e => {
    const m = e.data; if (!m || m.src !== 'wgp-main') return;
    if (m.type === 'state') { d = m; draw(); } else if (m.type === 'time') { tm = `${String(Math.floor(m.s / 60)).padStart(2, '0')}:${String(m.s % 60).padStart(2, '0')}`; const t = $('#tm'); if (t) t.textContent = tm; }
  });
  window.addEventListener('keydown', e => { if (['ArrowRight', ' ', 'PageDown'].includes(e.key)) send('next'); if (['ArrowLeft', 'PageUp'].includes(e.key)) send('prev'); });
  draw(); send('hello');
}
