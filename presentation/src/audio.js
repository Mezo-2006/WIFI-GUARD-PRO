// Optional sound, synthesized live with WebAudio (no files). Off by default.
let ctx = null, master = null, drone = null, on = false;

function boot() {
  if (ctx) return;
  const AC = window.AudioContext || window.webkitAudioContext;
  if (!AC) return;
  ctx = new AC(); master = ctx.createGain(); master.gain.value = 0; master.connect(ctx.destination);
  // ambience: two detuned sines through a slow low-pass sweep
  const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 380; lp.connect(master);
  [55, 82.6, 110.4].forEach((f, i) => {
    const o = ctx.createOscillator(); o.type = i ? 'sine' : 'triangle'; o.frequency.value = f;
    const g = ctx.createGain(); g.gain.value = 0.12 / (i + 1); o.connect(g); g.connect(lp); o.start();
  });
  const lfo = ctx.createOscillator(); lfo.frequency.value = 0.07;
  const lg = ctx.createGain(); lg.gain.value = 140; lfo.connect(lg); lg.connect(lp.frequency); lfo.start();
  drone = lp;
}

function blip(freq, dur = 0.12, type = 'sine', vol = 0.12, slide = 0) {
  if (!on || !ctx) return;
  const t = ctx.currentTime, o = ctx.createOscillator(), g = ctx.createGain();
  o.type = type; o.frequency.setValueAtTime(freq, t);
  if (slide) o.frequency.exponentialRampToValueAtTime(freq * slide, t + dur);
  g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(vol, t + 0.01); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  o.connect(g); g.connect(master); o.start(t); o.stop(t + dur + 0.02);
}

export const sound = {
  get on() { return on; },
  toggle() {
    boot(); if (!ctx) return false;
    on = !on; ctx.resume();
    master.gain.cancelScheduledValues(ctx.currentTime);
    master.gain.linearRampToValueAtTime(on ? 0.5 : 0, ctx.currentTime + 0.8);
    if (on) blip(660, 0.2, 'sine', 0.1);
    return on;
  },
  tick() { blip(1320, 0.05, 'triangle', 0.05); },
  next() { blip(300, 0.35, 'sine', 0.1, 2.2); },
  prev() { blip(500, 0.3, 'sine', 0.08, 0.5); },
  good() { blip(660, 0.12, 'sine', 0.09); setTimeout(() => blip(990, 0.18, 'sine', 0.09), 90); },
  bad() { blip(160, 0.4, 'sawtooth', 0.07, 0.6); },
  open() { blip(110, 1.6, 'sine', 0.16, 4); },
};
