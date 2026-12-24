/* Lab page: a globe that races the connection round the world, a sonar you can hear, and the open ports. */
(() => {
  const CITY = {'us-east-1': ['Virginia', 38.9, -77.4], 'us-west-2': ['Oregon', 45.8, -119.7], 'ca-central-1': ['Montreal', 45.5, -73.6],
    'sa-east-1': ['São Paulo', -23.5, -46.6], 'eu-west-2': ['London', 51.5, -0.1], 'eu-central-1': ['Frankfurt', 50.1, 8.7],
    'me-central-1': ['Dubai', 25.2, 55.3], 'af-south-1': ['Cape Town', -33.9, 18.4], 'ap-south-1': ['Mumbai', 19.1, 72.9],
    'ap-southeast-1': ['Singapore', 1.35, 103.8], 'ap-northeast-1': ['Tokyo', 35.7, 139.7], 'ap-southeast-2': ['Sydney', -33.9, 151.2]};
  const HOME = {EG: [30, 31.2], SA: [24.7, 46.7], AE: [25.2, 55.3], JO: [31.9, 35.9], GB: [51.5, -0.1], DE: [50.1, 8.7], FR: [48.9, 2.3],
    US: [39, -95], CA: [45.5, -73.6], IN: [19.1, 72.9], BR: [-23.5, -46.6], AU: [-33.9, 151.2], JP: [35.7, 139.7]};
  /* very rough coastlines [lon, lat], only used to sprinkle dots where land is */
  const LAND = [
    [[-168,66],[-140,70],[-95,72],[-80,62],[-55,52],[-70,42],[-81,25],[-97,26],[-87,15],[-78,8],[-92,15],[-110,23],[-124,40],[-135,58],[-165,55]],
    [[-78,8],[-60,10],[-35,-6],[-40,-22],[-58,-38],[-68,-55],[-75,-45],[-71,-18],[-81,-5]],
    [[-17,15],[-6,36],[10,37],[32,31],[43,12],[51,11],[40,-3],[35,-25],[20,-35],[12,-17],[9,4],[-8,4]],
    [[-10,36],[-9,43],[-2,48],[-5,58],[10,55],[8,63],[25,71],[60,70],[100,77],[180,68],[160,60],[140,55],[135,44],[122,40],[122,30],[108,18],[105,9],[98,8],[94,17],[90,22],[80,8],[72,20],[57,25],[48,30],[56,18],[43,12],[35,28],[35,36],[27,37],[22,37],[13,45],[3,43]],
    [[113,-22],[130,-12],[143,-11],[153,-27],[146,-39],[131,-32],[115,-34]],
    [[-55,60],[-20,70],[-30,83],[-60,82],[-55,68]], [[130,31],[141,36],[142,45],[137,37]], [[-8,50],[2,51],[-2,56],[-5,58],[-4,53]],
    [[95,5],[106,-6],[141,-9],[118,4],[104,1]], [[166,-46],[174,-35],[178,-38],[171,-44]], [[44,-25],[50,-13],[44,-16]]];
  const inside = (x, y, p) => p.reduce((hit, [x1, y1], i) => { const [x2, y2] = p[(i + 1) % p.length];
    return (y1 > y) !== (y2 > y) && x < (x2 - x1) * (y - y1) / (y2 - y1) + x1 ? !hit : hit; }, false);
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const rad = d => d * Math.PI / 180;
  const vec = (lat, lon) => [Math.cos(rad(lat)) * Math.sin(rad(lon)), Math.sin(rad(lat)), Math.cos(rad(lat)) * Math.cos(rad(lon))];
  const DOTS = [];
  for (let lat = -56; lat <= 80; lat += 2.6) { const step = 2.6 / Math.max(.25, Math.cos(rad(lat)));
    for (let lon = -180; lon < 180; lon += step) if (LAND.some(p => inside(lon, lat, p))) DOTS.push(vec(lat, lon)); }

  /* ---------- the globe ---------- */
  const gc = $('#lb-globe'), results = {};
  let spin = -31, tilt = 22, drag = null, started = 0, running = false;
  const home = () => HOME[ST?.static?.country] || HOME.EG;
  const km = (a, b) => 6371 * Math.acos(Math.min(1, vec(...a).reduce((s, v, i) => s + v * vec(...b)[i], 0)));
  const colorOf = ms => ms < 100 ? '#4ef0b0' : ms < 220 ? '#ffc857' : '#ff5d73';

  function project([x, y, z], cx, cy, R) {
    const a = rad(spin), b = rad(tilt);
    const x1 = x * Math.cos(a) + z * Math.sin(a), z1 = -x * Math.sin(a) + z * Math.cos(a);
    const y2 = y * Math.cos(b) - z1 * Math.sin(b), z2 = y * Math.sin(b) + z1 * Math.cos(b);
    return [cx + x1 * R, cy - y2 * R, z2];
  }
  function arc(p, q, u) {                                    // great circle from p to q, lifted off the surface
    const om = Math.acos(Math.max(-1, Math.min(1, p[0] * q[0] + p[1] * q[1] + p[2] * q[2]))) || .001;
    const s = k => Math.sin(k * om) / Math.sin(om), lift = 1 + Math.sin(u * Math.PI) * om * .17;
    return [0, 1, 2].map(i => (p[i] * s(1 - u) + q[i] * s(u)) * lift);
  }
  const shows = ([px, py, z], cx, cy, R) => z > 0 || Math.hypot(px - cx, py - cy) > R;   // not hidden by the planet
  function fit(c) { const d = devicePixelRatio || 1, w = c.clientWidth, h = c.clientHeight;
    if (c.width !== w * d || c.height !== h * d) { c.width = w * d; c.height = h * d; }
    const x = c.getContext('2d'); x.setTransform(d, 0, 0, d, 0, 0); x.clearRect(0, 0, w, h); return [x, w, h]; }

  function drawGlobe(ms) {
    const [x, w, h] = fit(gc), R = Math.min(w, h) * .4, cx = w / 2, cy = h / 2, t = ms / 1000;
    if (!drag && !still) spin -= .06;
    const glow = x.createRadialGradient(cx, cy, R * .7, cx, cy, R * 1.35);
    glow.addColorStop(0, 'rgba(92,120,255,.35)'); glow.addColorStop(1, 'transparent');
    x.fillStyle = glow; x.fillRect(0, 0, w, h);
    const sea = x.createRadialGradient(cx - R * .35, cy - R * .4, R * .1, cx, cy, R);
    sea.addColorStop(0, '#1d2568'); sea.addColorStop(1, '#090c28');
    x.fillStyle = sea; x.beginPath(); x.arc(cx, cy, R, 0, 7); x.fill();
    x.fillStyle = '#7d8cff';
    for (const v of DOTS) { const [px, py, z] = project(v, cx, cy, R); if (z > 0) { x.globalAlpha = .2 + z * .7; x.fillRect(px - 1.1, py - 1.1, 2.2, 2.2); } }
    x.globalAlpha = 1;

    const me = vec(...home()), [hx, hy, hz] = project(me, cx, cy, R);
    Object.entries(CITY).forEach(([id, [name, lat, lon]], n) => {
      const r = results[id]; if (!r) return;
      const to = vec(lat, lon), color = r.ms == null ? '#515a8f' : colorOf(r.ms);
      const grow = still ? 1 : Math.min(1, (ms - r.at) / 900);
      if (r.ms != null) {
        x.strokeStyle = color; x.lineWidth = 1.6; x.shadowColor = color; x.shadowBlur = 8;
        let pen = false; x.beginPath();
        for (let k = 0; k <= 96 * grow; k++) { const p = project(arc(me, to, k / 96), cx, cy, R);
          if (shows(p, cx, cy, R)) { x[pen ? 'lineTo' : 'moveTo'](p[0], p[1]); pen = true; } else pen = false; }
        x.stroke();
        if (grow === 1 && !still) {                          // a packet flying there and back, 8x slower than life
          const trip = r.ms * 8 / 1000, u = ((t + n * .37) % trip) / trip, p = project(arc(me, to, u < .5 ? u * 2 : 2 - u * 2), cx, cy, R);
          if (shows(p, cx, cy, R)) { x.fillStyle = '#fff'; x.shadowBlur = 14; x.beginPath(); x.arc(p[0], p[1], 2.6, 0, 7); x.fill(); }
        }
        x.shadowBlur = 0;
      }
      const [px, py, z] = project(to, cx, cy, R);
      if (z > .05) { x.fillStyle = color; x.beginPath(); x.arc(px, py, 3.5, 0, 7); x.fill();
        x.font = '12px system-ui'; x.fillStyle = '#eef0ff'; x.globalAlpha = .35 + z * .65; x.fillText(name + (r.ms != null ? '  ' + r.ms + ' ms' : ''), px + 7, py + 4); x.globalAlpha = 1; }
    });
    if (hz > 0) { const u = (t % 1.6) / 1.6; x.strokeStyle = '#5ce1ff'; x.globalAlpha = 1 - u; x.beginPath(); x.arc(hx, hy, 5 + u * 18, 0, 7); x.stroke(); x.globalAlpha = 1;
      x.fillStyle = '#5ce1ff'; x.beginPath(); x.arc(hx, hy, 5, 0, 7); x.fill(); }
  }
  gc.onpointerdown = e => { drag = [e.clientX, e.clientY]; gc.setPointerCapture(e.pointerId); };
  gc.onpointerup = gc.onpointercancel = () => { drag = null; };
  gc.onpointermove = e => { if (!drag) return; spin += (e.clientX - drag[0]) * .35; tilt = Math.max(-70, Math.min(70, tilt + (e.clientY - drag[1]) * .35)); drag = [e.clientX, e.clientY]; };

  function table() {
    const here = home();
    const rows = Object.entries(results).map(([id, r]) => ({name: CITY[id][0], ms: r.ms, km: Math.round(km(here, CITY[id].slice(1)) / 100) * 100}))
      .sort((a, b) => (a.ms ?? 1e9) - (b.ms ?? 1e9));
    $('#lb-ranks').innerHTML = rows.map(r => `<li><b>${esc(r.name)}</b><span>${r.km.toLocaleString()} km</span><em style="color:${r.ms == null ? 'var(--dim)' : colorOf(r.ms)}">${r.ms == null ? 'no answer' : r.ms + ' ms'}</em></li>`).join('');
    const far = rows.filter(r => r.ms != null).sort((a, b) => b.km - a.km)[0];
    if (!running && far) {                                   // light in fibre covers about 200 km per millisecond
      const best = Math.max(1, Math.round(far.km * 2 / 200));
      $('#lb-fact').textContent = `${far.name} is ${far.km.toLocaleString()} km away. Light in a fibre cable needs ${best} ms to go there and back; your packet took ${far.ms} ms.`;
    }
  }
  async function race() {
    if (running) return; running = true; started++;
    const b = $('#lb-go'); b.disabled = true; b.textContent = 'Racing…';
    Object.keys(results).forEach(k => delete results[k]); $('#lb-fact').textContent = ''; table();
    try {
      const r = await fetch(BASE + 'api/world', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: '{}'});
      const reader = r.body.getReader(), dec = new TextDecoder(); let buf = '';
      for (;;) { const {value, done} = await reader.read(); if (done) break; buf += dec.decode(value, {stream: true}); let i;
        while ((i = buf.indexOf('\n')) >= 0) { const e = JSON.parse(buf.slice(0, i)); buf = buf.slice(i + 1);
          if (e.error) throw new Error(e.error); if (CITY[e.region]) { results[e.region] = {ms: e.ms, at: performance.now()}; table(); } } }
    } catch (err) { toast(err.message || 'The race could not run.'); }
    running = false; b.disabled = false; b.textContent = 'Race again'; table();
  }
  $('#lb-go').onclick = race;

  /* ---------- sonar: every ping becomes a note; slower replies sound lower ---------- */
  const sc = $('#lb-sonar'); let audio = null, timer = null;
  const pitch = ms => Math.max(140, 1100 - ms * 3.2);
  function beep() {
    const ms = ST?.latency, o = audio.createOscillator(), g = audio.createGain(), at = audio.currentTime;
    o.type = ms == null ? 'sawtooth' : 'sine'; o.frequency.setValueAtTime(ms == null ? 80 : pitch(ms), at);
    g.gain.setValueAtTime(.16, at); g.gain.exponentialRampToValueAtTime(.001, at + .45);
    o.connect(g).connect(audio.destination); o.start(at); o.stop(at + .5);
    $('#lb-note').textContent = ms == null ? 'No reply: that low buzz is a lost packet.' : `${Math.round(ms)} ms, a ${Math.round(pitch(ms))} Hz note.`;
  }
  $('#lb-listen').onclick = () => {
    if (timer) { clearInterval(timer); timer = null; audio.close(); $('#lb-listen').textContent = 'Listen'; $('#lb-note').textContent = 'Silent.'; return; }
    audio = new AudioContext(); beep(); timer = setInterval(beep, 1000); $('#lb-listen').textContent = 'Mute';
  };
  function drawSonar(ms) {
    const [x, w, h] = fit(sc), lat = ST?.hist?.lat || [], cx = w / 2, cy = h / 2, R = Math.min(w, h) / 2 - 6, sweep = still ? 0 : ms / 1000 * 1.7;
    x.strokeStyle = '#2a3060';
    [1, .66, .33].forEach(k => { x.beginPath(); x.arc(cx, cy, R * k, 0, 7); x.stroke(); });
    for (let k = 0; k < 26; k++) { x.strokeStyle = '#5ce1ff'; x.globalAlpha = (1 - k / 26) * .5; x.beginPath(); x.moveTo(cx, cy); x.lineTo(cx + Math.cos(sweep - k * .03) * R, cy + Math.sin(sweep - k * .03) * R); x.stroke(); }
    const last = lat.slice(-60);                             // the last minute, one dot a second; far out = slow
    last.forEach((v, i) => { const a = i / 60 * Math.PI * 2 - Math.PI / 2, d = v ? Math.min(1, .15 + v / (ST.warn_ms * 1.6)) * R : R;
      const lag = ((sweep - a) % 6.283 + 6.283) % 6.283; x.globalAlpha = .25 + .75 * Math.max(0, 1 - lag / 4);
      x.fillStyle = v ? colorOf(v) : '#ff5d73'; x.beginPath(); x.arc(cx + Math.cos(a) * d, cy + Math.sin(a) * d, v ? 3 : 5, 0, 7); x.fill(); });
    x.globalAlpha = 1;
  }

  /* ---------- open doors ---------- */
  const PORTS = {22: 'remote login (SSH)', 53: 'name lookups (DNS)', 68: 'getting an address (DHCP)', 80: 'web server', 323: 'clock sync', 443: 'secure web server',
    631: 'printing', 3306: 'MySQL database', 5353: 'local device discovery', 5432: 'database', 8000: 'test web server', 8080: 'web server', 47653: 'this app'};
  async function doors() {
    const list = await api('api/doors').catch(() => ({error: 'Could not read the ports.'}));
    if (list.error) { $('#lb-doors').innerHTML = `<p class="idle">${esc(list.error)}</p>`; return; }
    const open = list.filter(d => d.scope === 'network').length;
    $('#lb-doorsum').textContent = open ? `${open} can be reached from your network, ${list.length - open} only from this computer.` : `Nothing can be reached from outside. ${list.length} only this computer can use.`;
    $('#lb-doors').innerHTML = list.map(d => `<div class="door ${d.scope}"><b>${d.port}</b><span>${esc(PORTS[d.port] || d.program || 'unnamed service')}</span><small>${esc(d.proto)}, ${d.scope === 'network' ? 'open to network' : 'private'}</small></div>`).join('') || '<p class="idle">No open ports.</p>';
  }

  let doorsAt = 0;
  (function frame(ms) {
    if ($('#p-lab.on')) {
      drawGlobe(ms); drawSonar(ms);
      if (!started && ST) race();                            // the first visit starts the race by itself
      if (ms - doorsAt > 4000) { doorsAt = ms; doors(); }
    }
    requestAnimationFrame(frame);
  })(0);
})();
