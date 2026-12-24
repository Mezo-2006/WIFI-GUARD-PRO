/* Sentinel page: give an order, watch the rules live, hear the alarm from any page. */
(() => {
  const ORDERS = ['Tell me if something downloads more than 2 Mbps', 'Guard my video call', 'Warn me if the internet drops', 'Alert me when the connection gets slow'];
  const LABEL = {latency: 'Delay', jitter: 'Jitter', loss: 'Packet loss', download: 'Download', upload: 'Upload', score: 'Quality score', offline: 'Internet'};
  let seen = null, audio = null;

  ORDERS.forEach(text => { const b = document.createElement('button'); b.type = 'button'; b.textContent = text;
    b.onclick = () => { $('#sn-order').value = text; give(); }; $('#sn-ideas').appendChild(b); });

  function siren() {
    try { audio ||= new AudioContext(); const o = audio.createOscillator(), g = audio.createGain(), at = audio.currentTime;
      o.type = 'square'; [880, 620, 880, 620].forEach((f, i) => o.frequency.setValueAtTime(f, at + i * .16));
      g.gain.setValueAtTime(.08, at); g.gain.exponentialRampToValueAtTime(.001, at + .7); o.connect(g).connect(audio.destination); o.start(at); o.stop(at + .7); } catch {}
  }
  function paintSentinel(s) {
    const firing = s.rules.some(r => r.firing);
    $('#sn-eye').className = 'eye ' + (!s.rules.length ? 'asleep' : firing ? 'firing' : 'watching');
    $('#sn-state').textContent = !s.rules.length ? 'Asleep. Give it an order.' : firing ? 'Alarm!' : 'Standing guard';
    $('#sn-reply').textContent = s.reply;
    $('#sn-off').hidden = !s.rules.length && !s.reply;
    $('#sn-rules').innerHTML = s.rules.map(r => {
      const value = r.metric === 'offline' ? (r.now ? 'down' : 'reachable') : r.now == null ? '–' : `${Math.round(r.now * 10) / 10} ${r.unit}`;
      const limit = r.metric === 'offline' ? 'alarm when it drops' : `alarm ${r.when} ${r.value} ${r.unit} for ${r.seconds}s`;
      const fill = r.metric === 'offline' ? (r.now ? 100 : 0) : Math.min(100, (r.now || 0) / (r.value * 1.5 || 1) * 100);
      return `<div class="rule ${r.firing ? 'firing' : ''}"><div><b>${LABEL[r.metric]}</b><span>${esc(limit)}</span><em>${esc(value)}</em></div><div class="meter"><i style="width:${fill}%"></i></div></div>`;
    }).join('');
    $('#sn-log').innerHTML = s.alarms.length ? s.alarms.map(a => `<li class="bad"><b>${esc(a.message)}</b><small>${esc(a.time)}, ${esc(a.what)}</small></li>`).join('')
      : '<li class="idle">No alarms yet. Each one is also saved as a line in a TXT report.</li>';
    const top = s.alarms[0]?.id || 0;
    if (seen !== null && top > seen) { toast('Sentinel: ' + s.alarms[0].message); siren(); }
    seen = top;
    $('#nav button[data-p="sentinel"]').classList.toggle('ringing', firing);
  }
  async function give() {
    const order = $('#sn-order').value.trim(); if (!order) return $('#sn-order').focus();
    audio ||= new AudioContext();                               // browsers allow sound only after a click
    if (!CHATCFG) await refreshChat();
    if (!CHATCFG?.configured) { toast('Add your Groq key on the Assistant page first'); return go('assistant'); }
    const b = $('#sn-go'); b.disabled = true; b.textContent = 'Listening…';
    const s = await post('api/sentinel', {order, model: $('#model').value}).catch(() => ({error: 'The app did not answer.'}));
    b.disabled = false; b.textContent = 'Stand guard';
    if (s.error) return toast(s.error);
    paintSentinel(s);
  }
  $('#sn-form').onsubmit = e => { e.preventDefault(); give(); };
  $('#sn-off').onclick = async () => { paintSentinel(await post('api/sentinel', {order: ''})); };
  $('#sn-traffic').onclick = async () => {                      // a real speed test, to trip a download rule
    if (!CAT.length) await loadCat(); const t = CAT.find(x => x.args === '--speed');
    const r = t && await post('api/run', {id: t.id, param: ''}); toast(!r || r.error ? (r?.error || 'Speed test unavailable') : 'Downloading test data. Watch the meters.');
  };
  (async function poll() { try { paintSentinel(await api('api/sentinel')); } catch {} setTimeout(poll, 1000); })();
})();
