import catalog from '../catalog.json';
import { CAT_NAMES } from '../data.js';

const BLOCKS = '▁▂▃▄▅▆▇█';
const cnt = c => catalog.filter(x => x.cat === c).length;
const FACES = ['Dialog menu', 'Live dashboard', 'Command Center', 'Browser GUI'];

export default {
  title: 'Four ways to use it',
  blurb: 'A menu, a live dashboard, the Command Center and a web page.',
  shot: { pos: [10, 3, 30], look: [9, 0.5, 0], fov: 38, shift: [0.32, 0.1] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “The course asked for a menu. Member 4 built that, and three more ways to use the same tool, so everyone can pick what they like.”',
    '<b>Do:</b> click the four tabs, then the four colour themes.',
    'The menu is the classic text menu the course asked for. The live dashboard updates every two seconds. The Command Center is a full-screen control room with a search box. The browser page needs no terminal skills. There is also a one-line status view, <span class="mono">--mini</span>.',
    'Honest note: these pictures are re-creations of the real screens with example numbers. Real screenshots taken on Ubuntu would be even better.',
  ],
  html: `
    <h2 class="h2" style="position:absolute;left:120px;top:92px">Four ways to use it.</h2>
    <div class="faces seg" id="f-tabs">${FACES.map((f, i) => `<button class="btn" data-i="${i}" role="tab">${f}</button>`).join('')}</div>
    <div class="themes" id="f-themes"><span>Theme</span>${['neon', 'matrix', 'sunset', 'ocean'].map(t => `<button class="btn" data-t="${t}">${t}</button>`).join('')}</div>
    <div class="mock term" id="f-mock" data-theme="neon">
      <div class="pane" data-p="0"><div class="dlg"><h5>◉ WiFi Guard Pro — Main Menu</h5><ul>
        ${[['G', '◈ Graphical Interface (browser)'], ['0', '◈ Command Center (new)'], ['1', '▣ Live Dashboard (real-time)'], ['2', '◎ Internet Connection'], ['3', '⇄ Network Information'], ['4', '▤ Network Usage'], ['5', '✎ Reports & Logs'], ['6', '✦ AI Assistant'], ['7', '✧ Showcase & Labs'], ['8', '★ Advanced Tools'], ['9', '☰ Settings'], ['10', '◆ About']].map(([k, t], i) => `<li class="${i === 3 ? 'sel' : ''}">${k.padStart(2)}  ${t}</li>`).join('')}
      </ul></div></div>
      <div class="pane" data-p="1"><div class="grid2">
        <div class="bx"><h5>CONNECTION</h5>Status&nbsp;&nbsp;&nbsp;<b style="color:var(--c)">● ONLINE</b><br>Latency&nbsp;&nbsp;<span id="d-lat">22.3</span> ms → 8.8.8.8<br>Jitter&nbsp;&nbsp;&nbsp;3.6 ms<br>Quality&nbsp;&nbsp;<span style="color:var(--a)">███████████████████░░</span> 95% A+</div>
        <div class="bx"><h5>NETWORK</h5>Interface wlp2s0 (wifi) ▲ UP<br>Local IP&nbsp;&nbsp;192.168.1.42/24<br>Gateway&nbsp;&nbsp;192.168.1.1<br>Wi-Fi&nbsp;&nbsp;&nbsp;&nbsp;▂▄▆█ HomeNet-5G 82%</div></div>
        <div class="bx" style="margin-top:26px"><h5>TRAFFIC (wlp2s0)</h5>↓ Download <span id="d-dn">9.61</span> Mbps&nbsp;&nbsp;<span class="spark" id="s-dn"></span><br>↑ Upload&nbsp;&nbsp;&nbsp;253.2 Kbps&nbsp;&nbsp;<span class="spark" id="s-up" style="color:var(--c)"></span></div>
        <div class="bx" style="margin-top:26px"><h5>LATENCY</h5><span class="spark" id="s-lat" style="color:var(--a)"></span><br>min 14.1 ms&nbsp;&nbsp;avg 22.3 ms&nbsp;&nbsp;max 88.0 ms</div>
        <div class="t-d" style="margin-top:16px">[q] quit  [p] pause  [r] report  [d] doctor  [s] speed test  [w] watcher on/off</div></div>
      <div class="pane" data-p="2"><div class="cc">
        <ul class="nav"><li class="cur">◉ 1 Overview</li>${[['conn', 2], ['net', 3], ['usage', 4], ['reports', 5], ['ai', 6], ['labs', 7], ['classic', 8]].map(([c, n]) => `<li>${n} ${CAT_NAMES[c]} <span style="float:right">${cnt(c)}</span></li>`).join('')}<li class="t-d" style="margin-top:14px">● ONLINE</li></ul>
        <div><div class="bx" style="height:200px"><h5>PULSE</h5><canvas id="cc-ekg" height="150"></canvas></div><div class="bx" style="margin-top:26px;height:230px"><h5>TRAFFIC</h5><canvas id="cc-tr" height="190"></canvas></div><div class="t-d" style="margin-top:12px">/ search · ⏎ run · t theme · ? help</div></div>
        <div class="bx"><h5>QUALITY</h5><div style="font:400 120px/1 var(--serif);color:var(--a)">A</div><div class="t-d">/100 · forecast clear</div><div style="margin-top:14px;color:var(--c)">${catalog.length} tools</div><div class="t-d">palette search<br>live status bar</div></div></div></div>
      <div class="pane" data-p="3"><div class="gui"><div style="display:flex;gap:40px;align-items:center"><div class="ring"><i>95</i></div><div><h6>Your connection is excellent</h6><p>Everything checks out. Diagnosis runs on its own when you open the page.</p><p style="margin-top:8px;color:var(--c)">● 7 of 7 steps passed</p></div></div>
        <div class="tools">${catalog.filter(c => c.cat === 'conn').slice(0, 8).map(c => `<div>${c.title.replace(/^Outage watcher: /, 'Watcher: ')}<em>Run</em></div>`).join('')}</div></div></div>
    </div>`,
  init(el, api) {
    const tabs = [...el.querySelectorAll('#f-tabs .btn')], panes = [...el.querySelectorAll('.pane')], mock = el.querySelector('#f-mock');
    const sp = (n, k) => Array.from({ length: n }, () => BLOCKS[Math.min(7, Math.max(0, Math.round(k + (Math.random() - 0.5) * 6)))]).join('');
    const state = { dn: Array(70).fill(3), up: Array(70).fill(1), lat: Array(70).fill(2) };
    const show = i => {
      tabs.forEach((t, k) => { t.classList.toggle('on', k === i); t.setAttribute('aria-selected', k === i); });
      panes.forEach((p, k) => p.classList.toggle('on', k === i));
      api.gsap.fromTo(panes[i], { opacity: 0, y: 16 }, { opacity: 1, y: 0, duration: 0.45, ease: 'power2.out' }); api.sound.tick(); this._i = i;
    };
    tabs.forEach((t, i) => t.addEventListener('click', () => show(i)));
    el.querySelectorAll('#f-themes .btn').forEach(b => b.addEventListener('click', () => {
      mock.dataset.theme = b.dataset.t; el.querySelectorAll('#f-themes .btn').forEach(x => x.classList.toggle('on', x === b)); api.sound.tick();
    }));
    // live toys
    const cvE = el.querySelector('#cc-ekg'), cvT = el.querySelector('#cc-tr'); let ph = 0; const css = () => getComputedStyle(mock);
    const draw = () => {
      if (!this._on) return; requestAnimationFrame(draw);
      if (this._i === 2) {
        for (const [cv, kind] of [[cvE, 'e'], [cvT, 't']]) {
          const w = (cv.width = cv.clientWidth * 2 / api.scale), h = cv.height = cv.clientHeight * 2 / api.scale; const g = cv.getContext('2d'); g.clearRect(0, 0, w, h);
          g.strokeStyle = css().getPropertyValue('--a'); g.lineWidth = 3; g.beginPath();
          for (let x = 0; x < w; x += 4) {
            const t = (x + ph * 3) / 220; const f = t % 1; let y;
            if (kind === 'e') y = f < 0.12 ? 0.5 - Math.sin((f / 0.12) * Math.PI) * 0.42 : f < 0.18 ? 0.5 + Math.sin(((f - 0.12) / 0.06) * Math.PI) * 0.2 : 0.5;
            else y = 0.55 + Math.sin(t * 5) * 0.18 * Math.sin(t * 1.3) - Math.abs(Math.sin(t * 2.2)) * 0.15;
            x ? g.lineTo(x, y * h) : g.moveTo(x, y * h);
          }
          g.stroke();
        }
      }
      ph += 1.6;
    };
    this._timer = () => {
      if (api.paused) return;
      const push = (a, v) => { a.push(v); a.shift(); };
      push(state.dn, Math.round(Math.random() * 7)); push(state.up, Math.round(Math.random() * 3)); push(state.lat, Math.round(1 + Math.random() * 2 + (Math.random() > 0.93 ? 4 : 0)));
      const q = id => el.querySelector(id);
      if (q('#s-dn')) { q('#s-dn').textContent = state.dn.map(v => BLOCKS[v]).join(''); q('#s-up').textContent = state.up.map(v => BLOCKS[v]).join(''); q('#s-lat').textContent = state.lat.map(v => BLOCKS[v]).join(''); q('#d-lat').textContent = (20 + Math.random() * 5).toFixed(1); q('#d-dn').textContent = (6 + Math.random() * 6).toFixed(2); }
    };
    this._show = show; this._draw = draw;
  },
  enter(el, api) {
    const { gsap } = api;
    this._on = true; this._i = 0; this._show(0); this._draw(); this._iv = setInterval(this._timer, 450);
    el.querySelector('#f-mock').dataset.theme = 'neon';
    el.querySelectorAll('#f-themes .btn').forEach((x, i) => x.classList.toggle('on', i === 0));
    const parts = ['.faces', '.themes', '.mock'].map(s => el.querySelector(s)); gsap.set(parts, { opacity: 0 });
    return gsap.timeline().to(parts[0], { opacity: 1, duration: 0.6 }, 0.3).to(parts[1], { opacity: 1, duration: 0.6 }, 0.4)
      .fromTo(parts[2], { opacity: 0, scale: 0.97, y: 30 }, { opacity: 1, scale: 1, y: 0, duration: 1, ease: 'expo.out' }, 0.5);
  },
  leave() { this._on = false; clearInterval(this._iv); },
};
