/* Detective page: a live map of the connection that the AI investigates hop by hop. */
(() => {
  const PATH = [['traffic', 'Your apps'], ['adapter', 'Adapter'], ['wifi', 'Wi-Fi'], ['router', 'Router'],
                ['internet', 'Provider'], ['dns', 'DNS'], ['web', 'Websites']];
  const NAME = Object.fromEntries(PATH);
  const DRILLS = [['', 'Nothing'], ['mystery', 'Surprise me'], ['wifi', 'Weak Wi-Fi'], ['router', 'Dead router'],
                  ['internet', 'Provider outage'], ['dns', 'Broken DNS'], ['web', 'Hotel login page'], ['traffic', 'A download hog']];
  const COLOR = {idle: '#515a8f', testing: '#5ce1ff', ok: '#4ef0b0', warn: '#ffc857', bad: '#ff5d73'};
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const stage = $('#dt-stage'), canvas = $('#dt-canvas'), notes = $('#dt-notes'), box = $('#dt-verdict');
  let drill = '', busy = false, abort = null, culprit = null, caughtAt = 0, state = {}, pos = [];
  let score = [0, 0]; try { score = JSON.parse(sessionStorage.wgpScore || '[0,0]'); } catch {}

  /* ---------- controls ---------- */
  DRILLS.forEach(([id, label]) => {
    const b = document.createElement('button'); b.type = 'button'; b.textContent = label; b.dataset.d = id;
    b.setAttribute('aria-pressed', id === drill);
    b.onclick = () => { drill = id; $$('#dt-drills button').forEach(x => x.setAttribute('aria-pressed', x === b)); };
    $('#dt-drills').appendChild(b);
  });
  PATH.forEach(([id, label]) => {
    const li = document.createElement('li'); li.id = 'hop-' + id; li.innerHTML = `<b>${label}</b><span></span>`; $('#dt-hops').appendChild(li);
  });
  const showScore = () => { $('#dt-score').innerHTML = score[1] ? `<b>${score[0]}/${score[1]}</b> drills solved` : ''; };
  showScore();

  function setHop(id, s, text) {
    state[id] = s; const li = $('#hop-' + id);
    li.className = s; li.querySelector('span').textContent = text || '';
  }

  /* ---------- the map ---------- */
  function layout(w, h) {
    const tall = w < 620, n = PATH.length;
    pos = PATH.map((_, i) => tall
      ? [54 + Math.sin(i * 1.3) * 18, 44 + i * (h - 100) / (n - 1)]
      : [64 + i * (w - 128) / (n - 1), h * 0.5 - Math.sin(i * 1.15) * h * 0.17]);
    $$('#dt-hops li').forEach((li, i) => { li.style.left = (tall ? pos[i][0] + 40 : pos[i][0]) + 'px'; li.style.top = (tall ? pos[i][1] : pos[i][1] + 34) + 'px'; });
  }
  function bez(a, b, t) {                                  // point t (0..1) along the curve from a to b
    const tall = Math.abs(b[1] - a[1]) > Math.abs(b[0] - a[0]);
    const c1 = tall ? [a[0], (a[1] + b[1]) / 2] : [(a[0] + b[0]) / 2, a[1]];
    const c2 = tall ? [b[0], (a[1] + b[1]) / 2] : [(a[0] + b[0]) / 2, b[1]];
    const u = 1 - t, f = k => u * u * u * a[k] + 3 * u * u * t * c1[k] + 3 * u * t * t * c2[k] + t * t * t * b[k];
    return [f(0), f(1)];
  }
  const stars = Array.from({length: 70}, () => [Math.random(), Math.random(), Math.random() * 1.3 + .3]);

  function draw(ms) {
    const t = still ? 0 : ms / 1000, d = devicePixelRatio || 1, w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== w * d || canvas.height !== h * d) { canvas.width = w * d; canvas.height = h * d; }
    const x = canvas.getContext('2d'); x.setTransform(d, 0, 0, d, 0, 0); x.clearRect(0, 0, w, h);
    layout(w, h);
    x.fillStyle = '#aab4ff';
    stars.forEach(([sx, sy, r], i) => { x.globalAlpha = .18 + .16 * Math.sin(t * 1.3 + i); x.fillRect(sx * w, sy * h, r, r); });
    x.globalAlpha = 1;
    const cut = culprit ? PATH.findIndex(p => p[0] === culprit) : -1;

    for (let i = 0; i < pos.length - 1; i++) {             // links, then the packets travelling on them
      const a = pos[i], b = pos[i + 1], dead = cut >= 0 && i >= Math.max(cut - 1, 0);
      const s = state[PATH[i + 1][0]] || 'idle', color = dead ? COLOR.bad : COLOR[s === 'idle' ? 'idle' : s];
      x.strokeStyle = color; x.lineWidth = 2; x.globalAlpha = dead ? .35 : .55; x.setLineDash(dead ? [3, 9] : []);
      x.beginPath(); x.moveTo(a[0], a[1]);
      for (let k = 1; k <= 30; k++) x.lineTo(...bez(a, b, k / 30));
      x.stroke(); x.setLineDash([]); x.globalAlpha = 1;
      if (dead && i >= cut) continue;                       // nothing gets past the culprit
      const fast = state[PATH[i + 1][0]] === 'testing', count = fast ? 6 : busy ? 3 : 2;
      for (let k = 0; k < count; k++) {
        const u = (t * (fast ? 1.1 : .28) + k / count + i * .13) % 1, p = bez(a, b, u);
        x.fillStyle = dead ? COLOR.bad : fast ? COLOR.testing : '#b8c2ff';
        x.shadowColor = x.fillStyle; x.shadowBlur = 10; x.globalAlpha = dead ? 1 - u : .95;
        x.beginPath(); x.arc(p[0], p[1], fast ? 3 : 2.2, 0, 7); x.fill();
      }
      x.shadowBlur = 0; x.globalAlpha = 1;
    }

    pos.forEach(([px, py], i) => {
      const id = PATH[i][0], s = state[id] || 'idle', color = COLOR[s], guilty = id === culprit;
      const r = guilty ? 24 : 19;
      if (s === 'testing') {                                // radar sweep on the hop being tested
        for (let k = 0; k < 3; k++) { const u = (t * .9 + k / 3) % 1; x.strokeStyle = color; x.globalAlpha = 1 - u; x.beginPath(); x.arc(px, py, r + u * 34, 0, 7); x.stroke(); }
        x.globalAlpha = 1; x.lineWidth = 3; x.beginPath(); x.arc(px, py, r + 7, t * 5, t * 5 + 1.6); x.stroke();
      }
      if (guilty) {                                         // shockwave, then slow heartbeat
        const age = (ms - caughtAt) / 1000;
        if (age < 1.4 && !still) for (let k = 0; k < 3; k++) { const u = Math.max(0, age - k * .18); x.strokeStyle = color; x.lineWidth = 3; x.globalAlpha = Math.max(0, 1 - u); x.beginPath(); x.arc(px, py, r + u * 150, 0, 7); x.stroke(); }
        x.globalAlpha = .25 + .15 * Math.sin(t * 5); x.fillStyle = color; x.beginPath(); x.arc(px, py, r + 14, 0, 7); x.fill(); x.globalAlpha = 1;
      }
      const g = x.createRadialGradient(px - 6, py - 7, 2, px, py, r);
      g.addColorStop(0, s === 'idle' ? '#2b3170' : color); g.addColorStop(1, '#0d1030');
      x.shadowColor = color; x.shadowBlur = s === 'idle' ? 0 : 22; x.fillStyle = g;
      x.beginPath(); x.arc(px, py, r, 0, 7); x.fill(); x.shadowBlur = 0;
      x.strokeStyle = color; x.lineWidth = 2; x.stroke();
      const mark = {ok: '✓', warn: '!', bad: '✕'}[s];
      if (mark) { x.fillStyle = '#fff'; x.font = '700 16px system-ui'; x.textAlign = 'center'; x.textBaseline = 'middle'; x.fillText(mark, px, py + 1); }
    });
  }
  (function frame(ms) { if ($('#p-detective.on')) draw(ms); requestAnimationFrame(frame); })(0);

  /* ---------- the case ---------- */
  function note(cls, title, small) {
    const li = document.createElement('li'); li.className = cls; li.innerHTML = `<b>${esc(title)}</b><small>${esc(small || '')}</small>`;
    notes.appendChild(li); li.scrollIntoView({block: 'nearest'}); return li;
  }
  function reset() {
    state = {}; culprit = null; stage.className = 'stage'; notes.innerHTML = ''; box.className = 'card verdictbox';
    PATH.forEach(([id]) => setHop(id, 'idle', ''));
    box.innerHTML = '<h3>Verdict</h3><p class="idle"><span class="spin"></span> Collecting evidence…</p>';
  }
  let line = null;
  function onEvent(e) {
    if (e.type === 'probe') { setHop(e.hop, 'testing', 'testing…'); line = note('', 'Testing ' + NAME[e.hop], e.why); }
    else if (e.type === 'result') {
      setHop(e.hop, e.status, e.metric); line.className = e.status; line.querySelector('b').textContent = NAME[e.hop] + ': ' + e.finding;
    } else if (e.type === 'verdict') {
      const ok = e.culprit === 'none';
      if (!ok) { culprit = e.culprit; caughtAt = performance.now(); setHop(e.culprit, 'bad', state[e.culprit] ? $('#hop-' + e.culprit + ' span').textContent : ''); $('#hop-' + e.culprit).classList.add('culprit'); }
      stage.classList.add(ok ? 'clear' : 'caught'); box.className = 'card verdictbox ' + (ok ? 'clear' : 'caught');
      let drillLine = '';
      if (e.drill) {
        score = [score[0] + (e.drill.solved ? 1 : 0), score[1] + 1]; try { sessionStorage.wgpScore = JSON.stringify(score); } catch {} showScore();
        const fault = DRILLS.find(x => x[0] === e.drill.hop)[1].toLowerCase().replace('wi-fi', 'Wi-Fi').replace('dns', 'DNS');
        drillLine = `<div class="solved ${e.drill.solved ? '' : 'no'}">${e.drill.solved ? 'Solved. It caught the pretend fault: ' : 'Fooled it. The pretend fault was: '}${esc(fault)}.</div>`;
      }
      box.innerHTML = `<h3>Verdict</h3><h2>${esc(e.headline || (ok ? 'Nothing is broken' : NAME[e.culprit] + ' is the problem'))}</h2><p>${esc(e.explanation)}</p>` +
        (e.fix ? `<p class="fixline">${esc(e.fix)}</p>` : '') + `<div class="meter"><i></i></div><small class="idle">${e.confidence}% sure</small>` + drillLine;
      requestAnimationFrame(() => requestAnimationFrame(() => { const m = box.querySelector('.meter i'); if (m) m.style.width = e.confidence + '%'; }));
    } else if (e.type === 'wait') note('warn', 'The free AI limit was reached', `Carrying on by itself in ${e.seconds} seconds.`);
    else if (e.type === 'error') throw new Error(e.error);
  }

  async function pickModel() {
    if (!CHATCFG) await refreshChat();
    const ms = CHATCFG?.models || [];
    return [/llama-3\.3-70b/, /gpt-oss-20b/, /gpt-oss-120b/, /llama-4/, /qwen/].map(r => ms.find(m => r.test(m))).find(Boolean) || $('#model').value;
  }

  async function investigate() {
    if (busy) return abort?.abort();
    const model = await pickModel();
    if (!CHATCFG?.configured) { toast('Add your Groq key on the Assistant page first'); return go('assistant'); }
    busy = true; abort = new AbortController(); reset(); $('#dt-go').textContent = 'Stop'; $('#dt-flag').hidden = !drill;
    const queue = []; let open = true;
    const wait = ms => new Promise(r => setTimeout(r, ms));
    try {
      const r = await fetch(BASE + 'api/detective', {method: 'POST', headers: {'Content-Type': 'application/json'}, signal: abort.signal, body: JSON.stringify({model, drill, case: $('#dt-case').value})});
      if (!r.ok) throw new Error((await r.json().catch(() => ({}))).error || 'Could not start the investigation.');
      const reader = r.body.getReader(), dec = new TextDecoder(); let buf = '';
      const read = (async () => {
        for (;;) {
          const {value, done} = await reader.read(); if (done) break; buf += dec.decode(value, {stream: true}); let i;
          while ((i = buf.indexOf('\n')) >= 0) { const l = buf.slice(0, i); buf = buf.slice(i + 1); if (l.trim()) queue.push(JSON.parse(l)); }
        }
      })().finally(() => { open = false; });
      read.catch(() => {});                                   // reported by the await below
      while (open || queue.length) {                          // one event at a time, slow enough to follow
        const e = queue.shift();
        if (!e) { await wait(60); continue; }
        if (abort.signal.aborted) break;
        onEvent(e); await wait(e.type === 'probe' ? 900 : 500);
      }
      await read;
    } catch (err) {
      const stopped = err.name === 'AbortError';
      box.innerHTML = `<h3>Verdict</h3><p class="idle">${stopped ? 'Investigation stopped.' : esc(err.message)}</p>`;
      PATH.forEach(([id]) => { if (state[id] === 'testing') setHop(id, 'idle', ''); });
    }
    if (abort.signal.aborted) box.innerHTML = '<h3>Verdict</h3><p class="idle">Investigation stopped.</p>';
    busy = false; $('#dt-go').textContent = 'Investigate';
  }
  $('#dt-form').onsubmit = e => { e.preventDefault(); investigate(); };
})();
