import { MEMBERS } from '../data.js';

const names = MEMBERS.filter(m => !/^Member \d/.test(m.name)).map(m => m.name).join(' · ');

export default {
  title: 'WiFi Guard Pro',
  blurb: 'Opening: the signal chain appears out of the dark.',
  cls: 's-title',
  shot: { pos: [1, 3.4, 27], look: [0.5, 2.9, 0], fov: 38 },
  scene: { chain: 1, labels: false },
  notes: [
    'Start in the dark. Let the glowing signal run along the chain once before you speak.',
    '<b>Say:</b> “When the internet stops, most people just see a spinning page. WiFi Guard Pro finds out what actually broke and tells you how to fix it.”',
    'It is our Operating Systems project, Idea 1: a simple network monitoring system, written in Bash for Ubuntu. Six members worked on it.',
    'The glowing line behind me is the journey your data takes, in seven steps. You will see it all through the talk.',
  ],
  html: `
    <div style="position:absolute;left:120px;top:118px">
      <h1 class="disp" aria-label="WiFi Guard Pro">
        <span class="mask"><span class="w">WiFi Guard Pro</span></span>
      </h1>
      <p class="lead" style="margin-top:30px;max-width:none"><span class="l1" style="display:block">Finds out why your internet is not working,</span><span class="l2" style="display:block"><b>and tells you how to fix it.</b></span></p>
    </div>
    <div class="meta sm" style="bottom:128px"><span class="m1">Arab Academy for Science, Technology &amp; Maritime Transport</span><span class="m2">College of Engineering and Technology · Computer Engineering</span><span class="m3">Operating Systems · Idea 1: Simple Network Monitoring System${names ? ' · ' + names : ''}</span></div>`,
  enter(el, api) {
    const { gsap, scene } = api;
    const $ = s => el.querySelector(s);
    const rest = el.querySelectorAll('.l1,.l2,.m1,.m2,.m3');
    gsap.set($('.w'), { yPercent: 115 }); gsap.set(rest, { opacity: 0, y: 22 });
    const tl = gsap.timeline();
    if (api.intro) {
      scene.chainOpacity(0, 0); scene.resetPulse();
      scene.shot({ pos: [-26, 1.2, 30], look: [-9, 0.4, 0], fov: 30 }, 0);
      tl.add(() => { scene.chainOpacity(1, 2.0); scene.pulse({ speed: 0.06 }); }, 0.4)
        .add(() => scene.shot({ pos: [1, 3.4, 27], look: [0.5, 2.9, 0], fov: 38 }, 6.4), 0.6)
        .to($('.w'), { yPercent: 0, duration: 1.7, ease: 'expo.out' }, 3.4)
        .to(el.querySelectorAll('.l1,.l2'), { opacity: 1, y: 0, duration: 1.1, ease: 'power3.out', stagger: 0.2 }, 4.3)
        .to(el.querySelectorAll('.m1,.m2,.m3'), { opacity: 1, y: 0, duration: 1, ease: 'power3.out', stagger: 0.12 }, 5.2);
    } else {
      scene.resetPulse();
      tl.to($('.w'), { yPercent: 0, duration: 1.1, ease: 'expo.out' }, 0.2)
        .to(el.querySelectorAll('.l1,.l2'), { opacity: 1, y: 0, duration: 0.9, ease: 'power3.out', stagger: 0.12 }, 0.5)
        .to(el.querySelectorAll('.m1,.m2,.m3'), { opacity: 1, y: 0, duration: 0.8, ease: 'power3.out', stagger: 0.08 }, 0.8);
    }
    return tl;
  },
};
