/* The assistant's living core: a glowing blob that rests, thinks and speaks. */
(() => {
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let energy = 0;                                   // eases between moods so changes feel smooth
  const mood = () => !CHATBUSY ? 0.15 : (CHAT.at(-1)?.content ? 1 : 0.55);   // rest, thinking, speaking

  function draw(c, t) {
    const d = devicePixelRatio || 1, w = c.clientWidth, h = c.clientHeight;
    if (!w) return;
    if (c.width !== w * d) { c.width = w * d; c.height = h * d; }
    const x = c.getContext('2d'); x.setTransform(d, 0, 0, d, 0, 0); x.clearRect(0, 0, w, h);
    const cx = w / 2, cy = h / 2, R = Math.min(w, h) * 0.3;
    x.globalCompositeOperation = 'lighter';
    [[css('--acc'), 1, 3], [css('--acc2'), -1.3, 4], ['#ff6fd8', .8, 5]].forEach(([color, speed, lobes], i) => {
      x.beginPath();
      for (let k = 0; k <= 72; k++) {
        const a = k / 72 * Math.PI * 2;
        const wob = Math.sin(a * lobes + t * speed * (1 + energy * 2)) * (0.07 + energy * 0.16)
                  + Math.sin(a * 2 - t * 1.7 + i) * 0.05;
        const r = R * (1 + wob + i * 0.05);
        x[k ? 'lineTo' : 'moveTo'](cx + Math.cos(a) * r, cy + Math.sin(a) * r);
      }
      x.closePath();
      const g = x.createRadialGradient(cx, cy, R * 0.1, cx, cy, R * 1.5);
      g.addColorStop(0, 'transparent'); g.addColorStop(1, color);
      x.fillStyle = g; x.globalAlpha = 0.55; x.fill();
      x.strokeStyle = color; x.globalAlpha = 0.9; x.lineWidth = 1.2; x.stroke();
    });
    const heart = x.createRadialGradient(cx, cy, 0, cx, cy, R * (0.75 + energy * 0.2 + Math.sin(t * 2) * 0.05));
    heart.addColorStop(0, '#fff'); heart.addColorStop(0.25, css('--acc')); heart.addColorStop(1, 'transparent');
    x.globalAlpha = 0.8; x.fillStyle = heart; x.beginPath(); x.arc(cx, cy, R, 0, 7); x.fill();
    x.globalAlpha = 1; x.globalCompositeOperation = 'source-over';
  }

  const orb = () => { const c = document.createElement('canvas'); c.className = 'core'; c.setAttribute('aria-hidden', 'true'); return c; };
  document.querySelector('#p-assistant h1').prepend(orb());

  /* the chat welcome screen is rebuilt by drawChat(), so swap its icon for a core each time */
  const swap = () => document.querySelectorAll('#msgs .cwelcome .logo').forEach(l => l.replaceWith(orb()));
  new MutationObserver(swap).observe(document.querySelector('#msgs'), {childList: true});
  swap();

  (function frame(ms) {
    energy += (mood() - energy) * 0.06;
    if (document.querySelector('#p-assistant.on')) document.querySelectorAll('canvas.core').forEach(c => draw(c, still ? 1 : ms / 1000));
    requestAnimationFrame(frame);
  })(0);
})();
