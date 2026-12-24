import { LAYERS } from '../data.js';

export default {
  title: 'Where did it break?',
  blurb: 'The problem: one symptom, seven possible causes.',
  shot: { pos: [1, 5, 21], look: [0.5, 0.5, 0], fov: 40, shift: [0, 0.3] },
  scene: { chain: 1, labels: true, fault: 3 },
  notes: [
    '<b>Say:</b> “You know the moment: the page will not load. Is it your cable, your router, your internet provider, or something else? To most people these all look the same.”',
    'Watch the glowing signal: it travels along the chain and stops at a different place every few seconds. Each stop is a real way the connection can fail.',
    'The seven points are the seven checks our Network Doctor performs. Our project finds the broken one for you.',
  ],
  html: `
    <div style="position:absolute;left:120px;top:100px">
      <h2 class="h1"><span class="mask"><span class="a">The page won’t load.</span></span><span class="mask"><span class="b" style="color:var(--amber)">Where did it break?</span></span></h2>
      <p class="lead c" style="margin-top:34px;max-width:21em">One symptom. <b>Seven places it could break.</b></p>
    </div>
    <div class="sm hit" id="q-hint" style="position:absolute;right:120px;top:130px;text-align:right;max-width:340px"></div>`,
  enter(el, api) {
    const { gsap, scene } = api;
    const a = el.querySelectorAll('.mask>span'), c = el.querySelector('.c'), hint = el.querySelector('#q-hint');
    gsap.set(a, { yPercent: 115 }); gsap.set(c, { opacity: 0, y: 20 }); gsap.set(hint, { opacity: 0 });
    const names = LAYERS.map(l => l.name);
    let k = 3;
    const set = () => { scene.fault(k); hint.innerHTML = `The signal stopped at<br><b style="color:var(--coral);font-weight:500">${names[k]}</b>`; };
    set();
    this._t = setInterval(() => { k = (k + 2 + Math.floor(Math.random() * 3)) % 7; set(); }, 4600);
    return gsap.timeline()
      .to(a, { yPercent: 0, duration: 1.1, ease: 'expo.out', stagger: 0.2 }, 0.3)
      .to(c, { opacity: 1, y: 0, duration: 0.9, ease: 'power3.out' }, 1.3)
      .to(hint, { opacity: 1, duration: 1 }, 2.2);
  },
  leave() { clearInterval(this._t); },
};
