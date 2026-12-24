// Re-runs the exact accounting logic of quota_used_bytes() (modules/03-usage/quota.sh) on example traffic.
const CAP = 2000;           // demo cap in MiB (the real default is 0 = disabled)
const rid = () => Math.random().toString(16).slice(2, 10);

export default {
  title: 'Your total survives a restart',
  blurb: 'The computer forgets its counters when it restarts. We do not.',
  shot: { pos: [-12, 5, 30], look: [-8, 0.5, 0], fov: 38, shift: [-0.28, 0] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “Your computer counts the data you use, but it forgets that count every time it restarts. If we trusted it blindly, restarting would erase your monthly total. We keep our own running total.”',
    '<b>Do:</b> press “Download 300 MB” a few times, then “Restart the computer”. The blue line, the computer’s own counter, drops to zero. The amber line, our total, keeps climbing. Watch the bar turn amber at 80% and red at the cap.',
    'The traffic is an example, and the 2000 MB cap is an example (the real default is no cap, you choose one). The logic is the real one from the program.',
    'If you installed vnStat, the program uses its monthly numbers instead.',
  ],
  html: `
    <h2 class="h2" style="position:absolute;left:120px;top:92px;max-width:1500px">Restart the computer. <span class="m-mist">Your total stays.</span></h2>
    <div class="legend"><span><i style="background:#7fb2ff"></i>the computer’s own counter</span><span><i style="background:#ffb547"></i>our running total</span><span class="t-d">example traffic</span></div>
    <div class="u-chart"><canvas id="u-cv" aria-label="Chart of the kernel byte counter and the accumulated total"></canvas></div>
    <div class="u-btns"><button class="btn" id="u-burst">Download 300 MB</button><button class="btn bad" id="u-boot">Restart the computer</button><button class="btn" id="u-cycle">New month</button></div>
    <div class="u-side">
      <div class="capbar"><div class="tr"><i id="u-fill"></i><s style="left:80%"></s></div><div class="lv"><span id="u-used">0 MiB</span><span id="u-lvl">ok</span><span>monthly cap (example) ${CAP} MB</span></div></div>
      <div class="state" id="u-state"></div>
    </div>`,
  init(el, api) {
    const cv = el.querySelector('#u-cv'), g = cv.getContext('2d');
    const S = { counter: 0, key: '2026-12', acc: 0, last: 0, bid: rid(), sbid: '', hist: [], rate: 6, flash: 0 };
    const fit = () => { const r = cv.getBoundingClientRect(), d = devicePixelRatio || 1, sc = api.scale; cv.width = (r.width / sc) * d; cv.height = (r.height / sc) * d; };
    // the quota algorithm, 1:1 with quota_used_bytes()
    const quota = () => {
      const cur = S.counter; let acc = S.acc, last = S.last; const first = S.sbid === '';
      if (first || S.skey !== S.key) { acc = 0; last = cur; } else if (S.sbid !== S.bid || cur < last) last = 0;
      acc += cur - last; S.acc = acc; S.last = cur; S.sbid = S.bid; S.skey = S.key;
    };
    const tick = () => {
      if (api.paused) return;
      S.rate = Math.max(0.5, Math.min(14, S.rate + (Math.random() - 0.5) * 4));
      S.counter += S.rate * 0.4; quota();
      S.hist.push([S.counter, S.acc]); if (S.hist.length > 120) S.hist.shift(); ui();
    };
    const ui = () => {
      const pct = Math.floor((S.acc / CAP) * 100), lvl = pct >= 100 ? 'over the cap' : pct >= 80 ? 'warning' : 'ok';
      const col = lvl === 'ok' ? 'var(--jade)' : lvl === 'warning' ? 'var(--amber)' : 'var(--coral)';
      const f = el.querySelector('#u-fill'); f.style.width = Math.min(100, pct) + '%'; f.style.background = col;
      el.querySelector('#u-used').textContent = `${S.acc.toFixed(0)} MB · ${pct}%`; const l = el.querySelector('#u-lvl'); l.textContent = lvl; l.style.color = col;
      el.querySelector('#u-state').innerHTML = '';
      void `cycle&nbsp;&nbsp;&nbsp;&nbsp;<b>${S.key}</b><br>accumulated <b>${S.acc.toFixed(0)}</b><br>last&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<b>${S.last.toFixed(0)}</b><br>boot_id&nbsp;&nbsp;&nbsp;<b style="color:${S.flash > 0 ? 'var(--coral)' : 'var(--ice)'}">${S.bid}</b><br>counter&nbsp;&nbsp;&nbsp;<b>${S.counter.toFixed(0)}</b> MiB`;
    };
    const draw = () => {
      if (!this._on) return; requestAnimationFrame(draw);
      const w = cv.width, h = cv.height; if (!w) return; g.clearRect(0, 0, w, h);
      const max = Math.max(200, ...S.hist.map(p => Math.max(p[0], p[1]))) * 1.1, n = 120, dx = w / (n - 1), off = n - S.hist.length;
      g.strokeStyle = '#1b2a4a'; g.lineWidth = 1; g.font = `${Math.round(h / 28)}px Geist Mono, monospace`; g.fillStyle = '#5f7299';
      for (let i = 1; i <= 4; i++) { const y = h - (i / 4) * h * 0.92; g.beginPath(); g.moveTo(0, y); g.lineTo(w, y); g.stroke(); g.fillText(`${Math.round((max / 4) * i * 0.92 / 0.92)} MiB`, 8, y - 6); }
      if (max >= CAP * 0.8) { const y = h - (CAP * 0.8 / max) * h * 0.92 / 0.92 * 0.92; }
      const line = (idx, col, step, lw) => {
        g.beginPath(); g.strokeStyle = col; g.lineWidth = lw * (h / 520);
        S.hist.forEach((p, i) => { const x = (off + i) * dx, y = h - (p[idx] / max) * h * 0.92 - 4; if (!i) g.moveTo(x, y); else { if (step) g.lineTo(x, g._ly); g.lineTo(x, y); } g._ly = y; });
        g.stroke();
      };
      line(0, '#7fb2ff', false, 2.5); line(1, '#ffb547', false, 3.5);
      const last = S.hist[S.hist.length - 1]; if (last) { g.fillStyle = '#ffb547'; g.beginPath(); g.arc(w - dx * 0 - 6, h - (last[1] / max) * h * 0.92 - 4, 7 * (h / 520), 0, 7); g.fill(); }
      S.flash = Math.max(0, S.flash - 0.016);
    };
    el.querySelector('#u-burst').addEventListener('click', () => { S.counter += 300; S.rate = 12; quota(); api.sound.tick(); });
    el.querySelector('#u-boot').addEventListener('click', () => { S.counter = 0; S.bid = rid(); S.flash = 1.2; S.rate = 4; api.toast('Restarted: the computer’s counter went back to 0, our total did not'); api.sound.bad(); });
    el.querySelector('#u-cycle').addEventListener('click', () => { S.key = S.key === '2026-12' ? '2027-01' : '2026-12'; api.toast('New month: the total starts again'); api.sound.tick(); });
    this._start = () => {
      Object.assign(S, { counter: 0, acc: 0, last: 0, bid: rid(), sbid: '', skey: '', hist: [], key: '2026-12', rate: 6, flash: 0 });
      for (let i = 0; i < 40; i++) { S.rate = Math.max(0.5, Math.min(14, S.rate + (Math.random() - 0.5) * 4)); S.counter += S.rate * 0.4; quota(); S.hist.push([S.counter, S.acc]); }
      fit(); ui(); this._on = true; draw(); this._iv = setInterval(tick, 400);
    };
    this._fit = fit;
  },
  enter(el, api) {
    const { gsap } = api; this._start();
    const parts = ['.legend', '.u-chart', '.u-btns', '.u-side'].map(s => el.querySelector(s));
    gsap.set(parts, { opacity: 0 });
    return gsap.timeline().to(parts[1], { opacity: 1, duration: 0.8 }, 0.3).to(parts[0], { opacity: 1, duration: 0.6 }, 0.6)
      .fromTo(parts[3], { x: 30 }, { opacity: 1, x: 0, duration: 0.7 }, 0.7).to(parts[2], { opacity: 1, duration: 0.6 }, 1.0)
      .add(() => this._fit(), 0.9);
  },
  leave() { this._on = false; clearInterval(this._iv); },
};
