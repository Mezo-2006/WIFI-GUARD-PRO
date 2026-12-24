import { MEMBERS } from '../data.js';

const COLORS = ['#ffb547', '#7fb2ff', '#4fd6a5', '#ff8fb1', '#c9a8ff', '#5fe0f0'];

export default {
  title: 'Six members, one tool',
  blurb: 'One folder per member, assembled by one router.',
  shot: { pos: [16, 5, 34], look: [10, 0, 0], fov: 38, shift: [0.25, 0.1] },
  scene: { chain: 0, pulse: false },
  notes: [
    '<b>Say:</b> “Six of us built this. Five of us each own one part from the course description, and one member built the extras.”',
    'Click each column: it shows what the course asked that person for, and what they added on top.',
    'Every member must explain their own part to the TA, so this slide is the map of who explains what.',
    'Member 6 is inferred from the project history (AI assistant, labs, phone dashboard, browser interface). Correct the role if it is different. Names are placeholders: edit them in presentation/src/data.js.',
  ],
  html: `
    <h2 class="h2" style="position:absolute;left:120px;top:96px;max-width:1000px">Six members, one part each.<br><span class="m-mist">One router joins them.</span></h2>
    <div class="slabs">${MEMBERS.map((m, i) => `
      <button class="slab" data-i="${i}" style="--c:${COLORS[i]}" aria-label="${m.role}, member ${m.n}">
        <span class="fo">modules/<br>${m.folder}</span>
        <span><span class="ro">${m.role}</span><div class="nm">${m.name}</div></span>
      </button>`).join('')}</div>
    <div class="router"><span>wifiguard.sh</span><span>CLI router · lib/common.sh · lib/ui_kit.sh · config/wifiguard.conf</span></div>
    <div class="detail" id="t-detail" aria-live="polite"></div>`,
  init(el, api) {
    const slabs = [...el.querySelectorAll('.slab')], d = el.querySelector('#t-detail');
    const show = i => {
      const m = MEMBERS[i]; slabs.forEach((s, k) => s.classList.toggle('sel', k === i));
      d.innerHTML = `<h3 style="color:${COLORS[i]}">${m.role}</h3><div class="sm">${m.name} · ${m.branch ? 'extras' : 'branch member' + m.n + '-' + m.folder.split('-')[1]}</div>
        ${m.spec.length ? `<div class="part"><h4>The course asked for</h4><ul>${m.spec.map(x => `<li>${x}</li>`).join('')}</ul></div>` : '<div class="part"><h4>The course asked for</h4><ul><li style="color:var(--mist)">Nothing. All of this is beyond the spec.</li></ul></div>'}
        <div class="part ex"><h4>We added</h4><ul>${m.extras.slice(0, 6).map(x => `<li>${x}</li>`).join('')}</ul></div>
        `;
      api.gsap.fromTo(d.children, { opacity: 0, y: 14 }, { opacity: 1, y: 0, duration: 0.45, stagger: 0.06, ease: 'power2.out' });
      api.sound.tick();
    };
    slabs.forEach((s, i) => s.addEventListener('click', () => show(i)));
    this._show = show;
  },
  enter(el, api) {
    const { gsap } = api, slabs = el.querySelectorAll('.slab'), r = el.querySelector('.router');
    gsap.set(slabs, { y: -700, opacity: 0 }); gsap.set(r, { scaleX: 0, transformOrigin: '0 50%', opacity: 0 });
    el.querySelector('#t-detail').innerHTML = '';
    slabs.forEach(s => s.classList.remove('sel'));
    return gsap.timeline()
      .to(slabs, { y: 0, opacity: 1, duration: 1.15, ease: 'bounce.out', stagger: 0.16 }, 0.3)
      .to(r, { scaleX: 1, opacity: 1, duration: 0.9, ease: 'expo.out' }, 1.6)
      .add(() => this._show(0), 2.3);
  },
};
