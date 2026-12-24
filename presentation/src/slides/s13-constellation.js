import catalog from '../catalog.json';
import { CAT_NAMES, CAT_COLORS } from '../data.js';

const cats = [...new Set(catalog.map(c => c.cat))];

export default {
  title: 'All fifty commands',
  blurb: 'Every command in one 3D map. Drag to rotate, hover to read.',
  shot: { pos: [0, 11, 30], look: [0, 0, 0], fov: 42, shift: [0.16, 0.02] },
  scene: { chain: 0, labels: false, orbit: true, morph: 1, pulse: false },
  notes: [
    '<b>Say:</b> “This is everything the project can do, in one map. Each dot is a command, grouped by colour.”',
    '<b>Do:</b> drag to rotate, scroll to zoom, hover a dot to read what it does. Click a group on the left to bring it forward.',
    `There are ${catalog.length} dots because the Command Center lists ${catalog.length} commands.`,
    'Honest limits: some tools need a small extra program and show an install hint if it is missing. The AI assistant needs internet and a key. The browser page and phone dashboard need python3. The core of the project is pure Bash.',
  ],
  html: `
    <div class="cons-l"><h2 class="h1">All fifty.</h2><p class="lead" style="margin-top:18px;max-width:15em">Every dot is a command. Hover to read it.</p></div>
    <div class="cats" id="k-cats" role="group" aria-label="Categories">${cats.map(c => `<button data-c="${c}" style="--c:${CAT_COLORS[c]}"><i></i><span style="font:500 24px var(--sans);text-align:left">${CAT_NAMES[c]}</span><span>${catalog.filter(x => x.cat === c).length}</span></button>`).join('')}</div>
    <div class="sm" style="position:absolute;right:120px;bottom:140px;text-align:right">Drag to rotate · scroll to zoom · hover a dot</div>`,
  init(el, api) {
    const tip = document.createElement('div'); tip.id = 'tip'; document.body.appendChild(tip); this._tip = tip;
    const btns = [...el.querySelectorAll('#k-cats button')]; let cur = null;
    btns.forEach(b => b.addEventListener('click', () => {
      cur = cur === b.dataset.c ? null : b.dataset.c; btns.forEach(x => x.classList.toggle('sel', x.dataset.c === cur)); api.scene.focusCategory(cur); api.scene.faceCategory(cur); api.sound.tick();
    }));
    this._reset = () => { cur = null; btns.forEach(x => x.classList.remove('sel')); };
  },
  enter(el, api) {
    const { gsap, scene } = api, tip = this._tip; this._reset();
    scene.onTool((c, x, y) => {
      if (!c) { tip.style.opacity = 0; return; }
      tip.innerHTML = `<b>${c.title}</b><code>wifiguard ${c.flag}</code><div style="margin-top:6px">${c.desc}</div>${c.needs ? `<div class="t-d" style="margin-top:6px">needs: ${c.needs}</div>` : ''}`;
      tip.style.left = Math.min(innerWidth - 450, x + 18) + 'px'; tip.style.top = Math.min(innerHeight - 190, y + 18) + 'px'; tip.style.opacity = 1;
    });
    const parts = [el.querySelector('.cons-l'), ...el.querySelectorAll('#k-cats button'), el.lastElementChild]; gsap.set(parts, { opacity: 0 });
    return gsap.timeline().to(parts[0], { opacity: 1, duration: 1.0 }, 1.0)
      .to(parts.slice(1), { opacity: 1, duration: 0.5, stagger: 0.07 }, 1.6);
  },
  leave() { this._tip.style.opacity = 0; },
};
