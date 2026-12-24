// "Guard", the AI assistant (module 06-agent). Facts come from modules/06-agent/README.md and tools.sh.
// The conversation is a scripted EXAMPLE, labelled as such on the slide: it is not a recording.
const AMBER = '#ffb547', JADE = '#4fd6a5', CORAL = '#ff5c5c';

export default {
  title: 'Meet Guard, the assistant',
  blurb: 'Finds the problem, explains it, and fixes it only when you say yes.',
  shot: { pos: [0, 1.6, 10.5], look: [0, 0.4, 0], fov: 38, shift: [0.26, 0.02] },
  scene: { chain: 0, pulse: false, morph: 0, robot: true, bloom: 0.8 },
  notes: [
    '<b>Say:</b> “This is Guard. You ask it a question in normal words, like why is my internet slow, and it investigates for you.”',
    'The robot appears in 3D. It follows your mouse with its head. Its eyes and the light on its antenna turn amber while it is thinking and green when it has an answer.',
    '<b>Click “Ask Guard”</b> to play an example. Guard runs read-only checks by itself, explains the cause in plain words, then <b>asks permission</b> before changing anything. Press Allow or Decline to show both outcomes.',
    'The conversation is an example written for this talk, not a recording. In the real tool the answer comes from a language model (Google Gemini free tier by default, Anthropic also works) and calls the same checks as the Network Doctor.',
    'Safety, the part to stress: read-only tools run freely. Eight action tools (flush DNS, renew the address, restart the network manager, Wi-Fi on/off, set DNS, change a setting, outage watcher, make a report) always show the exact command and wait for a yes. Public IP addresses and MAC endings are hidden before anything leaves the computer.',
    'No key or no internet? <code>--ai-diagnose</code> falls back to the built-in rule-based Doctor, so the tool never leaves you with nothing.',
  ],
  html: `
    <div style="position:absolute;left:0;top:0;width:1360px;height:1080px;background:linear-gradient(90deg,rgba(4,7,15,.95) 0,rgba(4,7,15,.9) 70%,rgba(4,7,15,0) 100%)"></div>
    <div class="ag">
      <h2 class="h1" style="font-size:92px">Meet Guard.</h2>
      <p class="lead" style="margin-top:10px;font-size:29px">An assistant that investigates your network, explains it in plain words, and fixes it only when you say yes.</p>
      <div class="chat" id="ag-chat" aria-live="polite"></div>
      <div style="margin-top:16px;display:flex;gap:14px;align-items:center">
        <button class="btn on" id="ag-ask">Ask Guard: “Why is my internet slow?”</button>
        <span class="sm" style="font-size:19px">Example conversation written for this talk</span>
      </div>
      <div class="facts">
        <div><b>Looks freely, changes nothing alone</b>8 fixing tools, each one waits for your yes.</div>
        <div><b>Keeps your details private</b>Public IP and device IDs are hidden before leaving your computer.</div>
        <div><b>Never leaves you stuck</b>No key or no internet? The built-in Doctor answers instead.</div>
      </div>
    </div>`,
  init(el) {
    el._chat = el.querySelector('#ag-chat');
  },
  enter(el, api) {
    const { gsap } = api, sc = api.scene, chat = el._chat, btn = el.querySelector('#ag-ask');
    if (el._tl) el._tl.kill(); if (el._demo) el._demo.kill();
    const head = el.querySelector('h2'), lead = el.querySelector('.lead'), facts = el.querySelectorAll('.facts div');
    const say = (cls, html) => { const d = document.createElement('div'); d.className = 'msg ' + cls; d.innerHTML = html; chat.appendChild(d); chat.scrollTop = chat.scrollHeight; gsap.from(d, { opacity: 0, y: 14, duration: 0.45, ease: 'power3.out' }); return d; };
    const reset = () => {
      chat.innerHTML = ''; btn.disabled = false; btn.classList.add('on');
      const d = document.createElement('div'); d.className = 'msg g'; d.id = 'ag-hello';
      d.innerHTML = 'Hi, I’m Guard. Ask me about your connection and I’ll look into it.'; chat.appendChild(d);
      sc && sc.robotMood(JADE, 0);
    };
    const play = () => {
      if (el._demo) el._demo.kill();
      btn.disabled = true; btn.classList.remove('on'); chat.innerHTML = '';
      const tl = gsap.timeline(); el._demo = tl;
      let tools, ask;
      tl.add(() => { say('u', 'Why is my internet slow?'); sc && sc.robotMood(AMBER, 1); })
        .add(() => {
          const g = say('g', 'Let me check.<div class="tools"><i>cable / Wi-Fi</i><i>address</i><i>router</i><i>internet</i><i>website names</i></div>');
          tools = [...g.querySelectorAll('i')];
        }, 1.0)
        .add(() => {}, 1.4);
      for (let k = 0; k < 5; k++) tl.add(() => { if (tools[k]) tools[k].classList.add('done'); }, 1.5 + k * 0.45);
      tl.add(() => {
        sc && sc.robotMood(JADE, 0.6);
        say('g', 'Your Wi-Fi and router are fine, but the <b>website-name server is not answering</b>, so pages cannot load. I can switch to a working one.');
      }, 4.0)
        .add(() => {
          sc && sc.robotMood(AMBER, 0);
          ask = say('ask', 'Guard wants to run: <code>set DNS to 1.1.1.1</code> on your active connection.<div class="row"><button class="btn" data-a="y">Allow</button><button class="btn bad" data-a="n">Decline</button></div>');
          ask.querySelectorAll('button').forEach(b => (b.onclick = () => {
            const yes = b.dataset.a === 'y'; ask.querySelectorAll('button').forEach(x => (x.disabled = true));
            say('u', yes ? 'Allow' : 'Decline');
            if (yes) {
              sc && sc.robotMood(AMBER, 1);
              gsap.delayedCall(0.9, () => { sc && sc.robotMood(JADE, 0.6); sc && sc.robotWave(true); say('g', 'Done. I checked again and websites now load. The problem was the DNS server.'); gsap.delayedCall(2.6, () => sc && sc.robotWave(false)); btn.disabled = false; btn.textContent = 'Play again'; });
            } else {
              sc && sc.robotMood(CORAL, 0);
              gsap.delayedCall(0.6, () => { sc && sc.robotMood(JADE, 0); say('g', 'Understood, I won’t change anything. You can set the DNS yourself in your network settings.'); btn.disabled = false; btn.textContent = 'Play again'; });
            }
          }));
        }, 5.8);
    };
    btn.onclick = play; btn.textContent = 'Ask Guard: “Why is my internet slow?”';
    reset();
    gsap.set([head, lead, chat, ...facts], { opacity: 0, y: 24 }); gsap.set(btn.parentElement, { opacity: 0 });
    const t = gsap.timeline();
    t.add(() => { sc && sc.robotWave(true); }, 1.2).add(() => { sc && sc.robotWave(false); }, 3.2)
      .to(head, { opacity: 1, y: 0, duration: 0.9, ease: 'power3.out' }, 1.0)
      .to(lead, { opacity: 1, y: 0, duration: 0.8, ease: 'power3.out' }, 1.3)
      .to(chat, { opacity: 1, y: 0, duration: 0.8, ease: 'power3.out' }, 1.6)
      .to(btn.parentElement, { opacity: 1, duration: 0.6 }, 2.0)
      .to(facts, { opacity: 1, y: 0, duration: 0.7, ease: 'power3.out', stagger: 0.12 }, 2.2);
    el._tl = t;
    return t;
  },
  leave(el, api) { if (el._tl) el._tl.kill(); if (el._demo) el._demo.kill(); api.gsap.killTweensOf(el.querySelectorAll('*')); api.scene && api.scene.robotWave(false); },
};
