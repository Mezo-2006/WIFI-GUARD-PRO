// The persistent 3D world: the signal chain (the 7 layers the Network Doctor walks) and,
// on demand, the constellation of the 50 tools. One WebGL context for the whole talk.
import * as THREE from 'three';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/examples/jsm/postprocessing/OutputPass.js';
import gsap from 'gsap';
import { LAYERS, CAT_COLORS } from './data.js';
import catalog from './catalog.json';

const COL = {
  idle: new THREE.Color('#3b4f7c'), ok: new THREE.Color('#4fd6a5'),
  fault: new THREE.Color('#ff5c5c'), active: new THREE.Color('#ffb547'),
};
const N = LAYERS.length;
const PTS = [[-10, 0, 1.6], [-6.6, 1.1, -1], [-3.2, 0.1, 0.9], [0.4, 1.3, -0.9], [3.9, 0.1, 1.1], [7.4, 1.2, -0.8], [10.8, 0.2, 0.7]]
  .map(p => new THREE.Vector3(...p));

export function createScene(canvas, labelRoot, { reduced = false } = {}) {
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
  } catch (e) { return null; }
  if (!renderer.getContext()) return null;

  const scene = new THREE.Scene();
  scene.background = new THREE.Color('#04070f');
  scene.fog = new THREE.FogExp2('#04070f', 0.035);
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;
  let pr = Math.min(window.devicePixelRatio || 1, 1.75);
  renderer.setPixelRatio(pr);

  const camera = new THREE.PerspectiveCamera(40, 16 / 9, 0.1, 200);
  const cam = { px: 0, py: 4, pz: 30, lx: 0, ly: 0.5, lz: 0, fov: 40, sx: 0, sy: 0 };
  const orbit = { yaw: 0, pitch: 0, zoom: 1, on: false };
  const mouse = { x: 0, y: 0 };

  // ── lighting ────────────────────────────────────────────────────────────
  scene.add(new THREE.HemisphereLight('#6f8fd8', '#04070f', 0.5));
  const key = new THREE.DirectionalLight('#aac4ff', 0.7); key.position.set(-6, 10, 8); scene.add(key);
  const pulseLight = new THREE.PointLight('#ffb547', 22, 9, 1.6); scene.add(pulseLight);

  // ── floor ───────────────────────────────────────────────────────────────
  const floor = new THREE.Mesh(new THREE.CircleGeometry(60, 64),
    new THREE.MeshStandardMaterial({ color: '#070d1c', metalness: 0.7, roughness: 0.5 }));
  floor.rotation.x = -Math.PI / 2; floor.position.y = -1.3; scene.add(floor);
  const grid = new THREE.GridHelper(90, 90, 0x1b2c55, 0x0d1731);
  grid.position.y = -1.29; grid.material.transparent = true; grid.material.opacity = 0.45; scene.add(grid);

  // ── the chain ───────────────────────────────────────────────────────────
  const curve = new THREE.CatmullRomCurve3(PTS, false, 'catmullrom', 0.5);
  const SEG = 420, RAD = 8;
  const baseTube = new THREE.Mesh(new THREE.TubeGeometry(curve, SEG, 0.035, RAD),
    new THREE.MeshBasicMaterial({ color: '#2a3c66', transparent: true }));
  const litTube = new THREE.Mesh(new THREE.TubeGeometry(curve, SEG, 0.06, RAD),
    new THREE.MeshBasicMaterial({ color: '#ffb547', transparent: true }));
  litTube.geometry.setDrawRange(0, 0);
  const chain = new THREE.Group(); chain.add(baseTube, litTube); scene.add(chain);
  const idxPerSeg = RAD * 6;

  const nodes = LAYERS.map((L, i) => {
    const g = new THREE.Group(); g.position.copy(curve.getPoint(i / (N - 1)));
    const base = new THREE.Mesh(new THREE.CylinderGeometry(0.55, 0.72, 0.2, 6),
      new THREE.MeshStandardMaterial({ color: '#0e1a33', metalness: 0.9, roughness: 0.3 }));
    const ring = new THREE.Mesh(new THREE.TorusGeometry(0.64, 0.028, 12, 72),
      new THREE.MeshBasicMaterial({ color: COL.idle.clone(), transparent: true }));
    ring.rotation.x = Math.PI / 2; ring.position.y = 0.12;
    const core = new THREE.Mesh(new THREE.OctahedronGeometry(0.24, 0),
      new THREE.MeshStandardMaterial({ color: '#111', emissive: COL.idle.clone(), emissiveIntensity: 1.6, roughness: 0.3 }));
    core.position.y = 0.62;
    const beam = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, 2.6, 6, 1, true),
      new THREE.MeshBasicMaterial({ color: COL.idle.clone(), transparent: true, opacity: 0.25, blending: THREE.AdditiveBlending, depthWrite: false }));
    beam.position.y = 1.5;
    const hit = new THREE.Mesh(new THREE.SphereGeometry(1, 8, 8), new THREE.MeshBasicMaterial({ visible: false }));
    hit.position.y = 0.5; hit.userData.index = i;
    g.add(base, ring, core, beam, hit);
    chain.add(g);
    const el = document.createElement('div'); el.className = 'nlabel'; el.textContent = L.name; labelRoot.appendChild(el);
    return { g, ring, core, beam, hit, el, color: COL.idle.clone(), state: 'idle', flash: 0, base };
  });

  // pulse + trail
  const head = new THREE.Mesh(new THREE.SphereGeometry(0.16, 16, 16), new THREE.MeshBasicMaterial({ color: '#ffe3b0' }));
  scene.add(head);
  const TRAIL = 14;
  const trail = Array.from({ length: TRAIL }, (_, k) => {
    const m = new THREE.Mesh(new THREE.SphereGeometry(0.12 * (1 - k / TRAIL), 8, 8),
      new THREE.MeshBasicMaterial({ color: '#ffb547', transparent: true, opacity: 0.55 * (1 - k / TRAIL) }));
    scene.add(m); return m;
  });

  const P = { t: 0, speed: 0.085, fault: null, hold: 0, running: true, auto: true, visible: 1, cap: 1 };
  let manual = null;

  // ── constellation (the 50 tools) ────────────────────────────────────────
  const cats = [...new Set(catalog.map(c => c.cat))];
  const perCat = {}; catalog.forEach(c => { perCat[c.cat] = (perCat[c.cat] || 0) + 1; });
  const seen = {};
  const target = catalog.map(c => {
    const k = cats.indexOf(c.cat), j = (seen[c.cat] = (seen[c.cat] ?? -1) + 1);
    const th = (k / cats.length) * Math.PI * 2 + j * 0.11;
    const r = 3.4 + j * 0.78;
    return new THREE.Vector3(Math.cos(th) * r, Math.sin(j * 1.25 + k) * 0.9 + (k % 2 ? 0.7 : -0.5), Math.sin(th) * r);
  });
  const start = catalog.map((_, i) => curve.getPoint(i / (catalog.length - 1)));
  const inst = new THREE.InstancedMesh(new THREE.IcosahedronGeometry(0.2, 1), new THREE.MeshBasicMaterial({ color: '#fff', toneMapped: false, fog: false }), catalog.length);
  catalog.forEach((c, i) => inst.setColorAt(i, new THREE.Color(CAT_COLORS[c.cat])));
  inst.instanceColor.needsUpdate = true; inst.visible = false; scene.add(inst);
  const hub = new THREE.Mesh(new THREE.IcosahedronGeometry(0.55, 2), new THREE.MeshBasicMaterial({ color: '#ffb547', toneMapped: false, fog: false }));
  hub.visible = false; scene.add(hub);
  const armLines = cats.map(c => {
    const idx = catalog.map((x, i) => (x.cat === c ? i : -1)).filter(i => i >= 0);
    const geo = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(), ...idx.map(() => new THREE.Vector3())]);
    const l = new THREE.Line(geo, new THREE.LineBasicMaterial({ color: CAT_COLORS[c], transparent: true, opacity: 0.28 }));
    l.visible = false; l.userData.idx = idx; scene.add(l); return l;
  });
  const M = { m: 0, focusCat: null }; const R = { y: 0, free: true, acc: 0 };
  const tmp = new THREE.Object3D(), tv = new THREE.Vector3();
  function layoutConstellation() {
    for (let i = 0; i < catalog.length; i++) {
      tv.lerpVectors(start[i], target[i], M.m);
      const dim = M.focusCat && catalog[i].cat !== M.focusCat;
      tmp.position.copy(tv); tmp.scale.setScalar((0.0001 + M.m) * (dim ? 0.22 : 1)); tmp.updateMatrix();
      inst.setMatrixAt(i, tmp.matrix);
    }
    inst.instanceMatrix.needsUpdate = true;
    armLines.forEach(l => {
      const a = l.geometry.attributes.position; a.setXYZ(0, 0, 0, 0);
      l.userData.idx.forEach((ti, k) => { tv.lerpVectors(start[ti], target[ti], M.m); a.setXYZ(k + 1, tv.x, tv.y, tv.z); });
      a.needsUpdate = true;
      l.material.opacity = M.focusCat ? (l.userData.cat === M.focusCat ? 0.6 : 0.08) : 0.28;
    });
    armLines.forEach((l, k) => { l.userData.cat = cats[k]; });
  }
  layoutConstellation();


  // ── Guard, the AI assistant (a small floating robot) ────────────────────
  const robot = new THREE.Group(); robot.visible = false; scene.add(robot);
  const RB = { s: 0, t0: -99, mood: new THREE.Color('#4fd6a5'), moodTo: new THREE.Color('#4fd6a5'), talk: 0, wave: 0 };
  const shell = new THREE.MeshStandardMaterial({ color: '#b9c8ee', metalness: 0.35, roughness: 0.32 });
  const dark = new THREE.MeshStandardMaterial({ color: '#0a1226', metalness: 0.6, roughness: 0.25 });
  const glow = new THREE.MeshBasicMaterial({ color: RB.mood.clone(), toneMapped: false });
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.72, 0.9, 10, 28), shell); body.position.y = -0.35; robot.add(body);
  const belt = new THREE.Mesh(new THREE.TorusGeometry(0.73, 0.035, 10, 60), glow); belt.rotation.x = Math.PI / 2; belt.position.y = -0.05; robot.add(belt);
  const chest = new THREE.Mesh(new THREE.CircleGeometry(0.2, 24), glow); chest.position.set(0, -0.45, 0.72); robot.add(chest);
  const headG = new THREE.Group(); headG.position.y = 1.2; robot.add(headG);
  const skull = new THREE.Mesh(new THREE.SphereGeometry(0.95, 36, 28), shell); skull.scale.set(1.08, 0.82, 0.92); headG.add(skull);
  const visor = new THREE.Mesh(new THREE.SphereGeometry(0.96, 36, 28, Math.PI * 0.08, Math.PI * 0.84, Math.PI * 0.3, Math.PI * 0.4), dark);
  visor.scale.set(1.1, 0.84, 0.94); headG.add(visor);
  const eyes = new THREE.Group(); eyes.position.set(0, 0.04, 0.88); headG.add(eyes);
  [-0.33, 0.33].forEach(x => { const e = new THREE.Mesh(new THREE.CapsuleGeometry(0.075, 0.16, 6, 14), glow); e.position.x = x; eyes.add(e); });
  [-1, 1].forEach(sx => {
    const ear = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.22, 0.16, 24), dark); ear.rotation.z = Math.PI / 2; ear.position.set(sx * 1.0, 0, 0); headG.add(ear);
    const er = new THREE.Mesh(new THREE.TorusGeometry(0.2, 0.025, 8, 30), glow); er.rotation.y = Math.PI / 2; er.position.set(sx * 1.09, 0, 0); headG.add(er);
  });
  const mast = new THREE.Mesh(new THREE.CylinderGeometry(0.03, 0.03, 0.5, 8), dark); mast.position.y = 0.95; headG.add(mast);
  const orb = new THREE.Mesh(new THREE.SphereGeometry(0.13, 18, 18), glow); orb.position.y = 1.25; headG.add(orb);
  const arms = [-1, 1].map(sx => {
    const g = new THREE.Group(); g.position.set(sx * 1.05, -0.15, 0.05);
    const a = new THREE.Mesh(new THREE.CapsuleGeometry(0.14, 0.5, 6, 16), shell); a.position.y = -0.35; g.add(a);
    const h = new THREE.Mesh(new THREE.SphereGeometry(0.2, 18, 18), dark); h.position.y = -0.82; g.add(h);
    g.userData.sx = sx; robot.add(g); return g;
  });
  const halo = new THREE.Mesh(new THREE.TorusGeometry(1.5, 0.03, 10, 90), new THREE.MeshBasicMaterial({ color: '#4fd6a5', transparent: true, opacity: 0.7, toneMapped: false, blending: THREE.AdditiveBlending, depthWrite: false }));
  halo.rotation.x = Math.PI / 2; halo.position.y = -1.55; robot.add(halo);
  const scan = new THREE.Mesh(new THREE.TorusGeometry(1, 0.02, 8, 90), new THREE.MeshBasicMaterial({ color: '#ffb547', transparent: true, opacity: 0, toneMapped: false, blending: THREE.AdditiveBlending, depthWrite: false }));
  scan.rotation.x = Math.PI / 2; scan.position.y = -1.55; robot.add(scan);
  const rl = new THREE.PointLight('#7fb2ff', 18, 14, 1.5); rl.position.set(-3, 2, 3); robot.add(rl);
  const rl2 = new THREE.PointLight('#ffb547', 10, 12, 1.5); rl2.position.set(3, 1, 2.5); robot.add(rl2);
  robot.position.set(0, 0.5, 0);
  function stepRobot(dt) {
    robot.visible = RB.s > 0.01; if (!robot.visible) return;
    RB.mood.lerp(RB.moodTo, Math.min(1, dt * 6)); glow.color.copy(RB.mood); halo.material.color.copy(RB.mood);
    robot.scale.setScalar(Math.max(0.0001, RB.s));
    robot.position.y = 0.5 + Math.sin(time * 1.6) * 0.14; robot.rotation.y = Math.sin(time * 0.5) * 0.12;
    headG.rotation.y += (mouse.x * 0.55 - headG.rotation.y) * Math.min(1, dt * 4);
    headG.rotation.x += (mouse.y * 0.28 - headG.rotation.x) * Math.min(1, dt * 4);
    headG.position.y = 1.2 + Math.sin(time * 1.6 + 0.6) * 0.04;
    const blink = (time % 4.2) > 4.08 ? 0.1 : 1;
    eyes.children.forEach(e => { e.scale.y += (blink * (1 + RB.talk * 0.25 * Math.sin(time * 14)) - e.scale.y) * 0.5; });
    orb.scale.setScalar(1 + Math.sin(time * 5) * (0.18 + RB.talk * 0.35));
    arms.forEach(g => { const w = g.userData.sx === 1 ? RB.wave : 0; g.rotation.z = g.userData.sx * (0.12 + Math.sin(time * 1.3) * 0.04) - w * 2.4 + Math.sin(time * 9) * 0.25 * w; });
    halo.rotation.z = time * 0.8; halo.scale.setScalar(1 + Math.sin(time * 2) * 0.04);
    const ts = time - RB.t0, sp = ts < 1.6 ? ts / 1.6 : 2;
    scan.material.opacity = sp < 1 ? (1 - sp) * 0.9 : 0; scan.scale.setScalar(0.4 + sp * 4);
  }

  // ── post-processing ─────────────────────────────────────────────────────
  const composer = new EffectComposer(renderer);
  composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(1280, 720), 0.62, 0.7, 0.22);
  composer.addPass(bloom); composer.addPass(new OutputPass());
  let useBloom = true;

  // ── sizing ──────────────────────────────────────────────────────────────
  let W = 1280, H = 720;
  function resize() {
    W = window.innerWidth; H = window.innerHeight;
    renderer.setPixelRatio(pr); renderer.setSize(W, H, false);
    composer.setPixelRatio(pr); composer.setSize(W, H);
    camera.aspect = W / H; camera.updateProjectionMatrix();
  }
  window.addEventListener('resize', resize); resize();

  // ── interaction ─────────────────────────────────────────────────────────
  const ray = new THREE.Raycaster(), ndc = new THREE.Vector2();
  let onNode = null, onTool = null, nodeClickable = false, hoverIdx = -1, drag = null;
  function pick(e) {
    ndc.set((e.clientX / W) * 2 - 1, -(e.clientY / H) * 2 + 1);
    ray.setFromCamera(ndc, camera);
  }
  canvas.addEventListener('pointerdown', e => {
    if (e.button !== 0) return;
    if (nodeClickable && chain.visible) {
      pick(e);
      const h = ray.intersectObjects(nodes.map(n => n.hit))[0];
      if (h) { onNode && onNode(h.object.userData.index); return; }
    }
    if (orbit.on) { drag = { x: e.clientX, y: e.clientY }; canvas.setPointerCapture(e.pointerId); canvas.classList.add('grabbing'); }
  });
  canvas.addEventListener('pointermove', e => {
    mouse.x = (e.clientX / W - 0.5) * 2; mouse.y = (e.clientY / H - 0.5) * 2;
    if (drag) {
      orbit.yaw -= (e.clientX - drag.x) * 0.006; orbit.pitch = THREE.MathUtils.clamp(orbit.pitch + (e.clientY - drag.y) * 0.004, -0.6, 0.7);
      drag = { x: e.clientX, y: e.clientY };
    } else if (inst.visible && onTool) {
      pick(e);
      const h = ray.intersectObject(inst)[0];
      const id = h ? h.instanceId : -1;
      if (id !== hoverIdx) { hoverIdx = id; onTool(id >= 0 ? catalog[id] : null, e.clientX, e.clientY); }
      canvas.style.cursor = id >= 0 ? 'pointer' : '';
    } else if (nodeClickable) {
      pick(e); canvas.style.cursor = ray.intersectObjects(nodes.map(n => n.hit))[0] ? 'pointer' : '';
    }
  });
  const endDrag = () => { drag = null; canvas.classList.remove('grabbing'); };
  canvas.addEventListener('pointerup', endDrag); canvas.addEventListener('pointercancel', endDrag);
  canvas.addEventListener('wheel', e => { if (orbit.on) { orbit.zoom = THREE.MathUtils.clamp(orbit.zoom * (1 + Math.sign(e.deltaY) * 0.06), 0.5, 1.6); } }, { passive: true });

  // ── frame loop ──────────────────────────────────────────────────────────
  const clock = new THREE.Clock(); let acc = 0, frames = 0, running = true, raf = 0, paused = false, time = 0;
  const v = new THREE.Vector3();
  function nodeTarget(i) {
    if (manual) return manual[i] || 'idle';
    if (!P.auto) return 'idle';
    const ti = i / (N - 1);
    if (P.fault !== null) {
      if (i < P.fault) return P.t >= ti - 0.002 ? 'ok' : 'idle';
      if (i === P.fault) return P.t >= ti - 0.02 ? 'fault' : 'idle';
      return 'idle';
    }
    return P.t >= ti - 0.002 ? 'ok' : 'idle';
  }
  function step(dt) {
    time += dt;
    // pulse motion
    const tMax = P.fault !== null ? Math.max(0, P.fault / (N - 1) - 0.012) : 1;
    if (P.running && !paused) {
      if (P.hold > 0) { P.hold -= dt; if (P.hold <= 0) { P.t = 0; } }
      else {
        P.t += dt * P.speed;
        if (P.t >= tMax) { P.t = tMax; P.hold = P.fault !== null ? 1.5 : 0.9; if (P.fault !== null) { nodes[P.fault].flash = 1; } }
      }
    }
    const t = P.t * P.cap;
    const showPulse = P.visible > 0.01 && M.m < 0.02;
    head.visible = showPulse; trail.forEach(m => (m.visible = showPulse));
    if (showPulse) {
      curve.getPoint(Math.min(t, 1), v); head.position.copy(v); pulseLight.position.copy(v).y += 0.8;
      pulseLight.intensity = (P.hold > 0 && P.fault !== null ? 5 : 22) * P.visible;
      head.scale.setScalar(P.hold > 0 && P.fault !== null ? Math.max(0.1, P.hold / 1.5) : 1);
      trail.forEach((m, k) => { curve.getPoint(Math.max(0, t - (k + 1) * 0.011), m.position); m.visible = t > 0.01; });
      litTube.geometry.setDrawRange(0, Math.floor((manual && manual.every(s => s === 'ok') ? 1 : Math.min(t, 1)) * SEG) * idxPerSeg);
    } else { pulseLight.intensity = 0; litTube.geometry.setDrawRange(0, 0); }
    // nodes
    nodes.forEach((n, i) => {
      const st = nodeTarget(i);
      if (st !== n.state) { n.state = st; if (st === 'ok' || st === 'fault') n.flash = 1; }
      n.color.lerp(COL[n.state], Math.min(1, dt * 9));
      n.ring.material.color.copy(n.color); n.beam.material.color.copy(n.color);
      n.core.material.emissive.copy(n.color);
      n.flash = Math.max(0, n.flash - dt * 1.6);
      n.core.material.emissiveIntensity = (n.state === 'idle' ? 0.9 : 2.2) + n.flash * 3;
      n.beam.material.opacity = (n.state === 'idle' ? 0.12 : 0.4 + n.flash * 0.4) * chain.userData.vis;
      n.core.rotation.y += dt * 0.9; n.core.position.y = 0.62 + Math.sin(time * 1.4 + i) * 0.05;
      const s = (1 - M.m) * (1 + n.flash * 0.18); n.g.scale.setScalar(Math.max(0.0001, s));
    });
    stepRobot(dt);
    // constellation spin
    if (inst.visible) { const ry = R.free ? (R.acc += dt * 0.05) : R.y + Math.sin(time * 0.3) * 0.06; inst.rotation.y = ry; hub.rotation.y = -ry * 2; armLines.forEach(l => (l.rotation.y = ry)); }
    // camera
    const px = cam.px, py = cam.py, pz = cam.pz;
    v.set(px - cam.lx, py - cam.ly, pz - cam.lz);
    const sph = new THREE.Spherical().setFromVector3(v);
    sph.theta += orbit.yaw + (reduced ? 0 : Math.sin(time * 0.11) * 0.035) + mouse.x * 0.025;
    sph.phi = THREE.MathUtils.clamp(sph.phi - orbit.pitch + mouse.y * 0.015, 0.2, 1.75);
    sph.radius *= orbit.zoom;
    v.setFromSpherical(sph);
    camera.position.set(cam.lx + v.x, cam.ly + v.y, cam.lz + v.z); camera.lookAt(cam.lx, cam.ly, cam.lz);
    camera.fov = cam.fov;
    if (cam.sx || cam.sy) camera.setViewOffset(W, H, -cam.sx * W, -cam.sy * H, W, H); else camera.clearViewOffset();
    camera.updateProjectionMatrix();
    // labels
    nodes.forEach(n => {
      if (!labelsOn || chain.userData.vis < 0.2 || M.m > 0.05) { n.el.style.opacity = 0; return; }
      v.copy(n.g.position); v.y += 1.0; v.project(camera);
      const x = (v.x * 0.5 + 0.5) * W, y = (-v.y * 0.5 + 0.5) * H;
      n.el.style.transform = `translate(${x}px,${y}px) translate(-50%,-100%)`;
      n.el.style.opacity = v.z < 1 ? chain.userData.vis : 0;
      n.el.dataset.s = n.state;
    });
    chain.visible = chain.userData.vis > 0.01;
    baseTube.material.opacity = chain.userData.vis; litTube.material.opacity = chain.userData.vis;
    nodes.forEach(n => { n.ring.material.opacity = chain.userData.vis; n.base.material.opacity = 1; });
    renderer.toneMappingExposure = 1.05;
  }
  chain.userData.vis = 0;
  let labelsOn = false;

  function frame() {
    raf = requestAnimationFrame(frame);
    if (!running) return;
    const dt = Math.min(clock.getDelta(), 0.05);
    step(dt);
    if (useBloom) composer.render(); else renderer.render(scene, camera);
    // auto quality: if the average frame is slow, lower resolution, then drop bloom
    acc += dt; frames++;
    if (acc > 3) {
      const ms = (acc / frames) * 1000; acc = 0; frames = 0;
      if (ms > 26) { if (pr > 1) { pr = 1; resize(); } else if (useBloom) useBloom = false; }
    }
  }
  frame();
  document.addEventListener('visibilitychange', () => { running = !document.hidden; clock.getDelta(); });

  // ── public API ──────────────────────────────────────────────────────────
  const api = {
    shot(s, dur = 1.8) {
      const to = { px: s.pos[0], py: s.pos[1], pz: s.pos[2], lx: s.look[0], ly: s.look[1], lz: s.look[2], fov: s.fov || 40, sx: s.shift?.[0] || 0, sy: s.shift?.[1] || 0 };
      gsap.to(cam, { ...to, duration: reduced ? 0 : dur, ease: 'power3.inOut', overwrite: true });
      gsap.to(orbit, { yaw: 0, pitch: 0, zoom: 1, duration: reduced ? 0 : dur * 0.7, ease: 'power2.inOut' });
    },
    chainOpacity(o, dur = 1) { gsap.to(chain.userData, { vis: o, duration: reduced ? 0 : dur, ease: 'power2.out' }); },
    pulse(o) { Object.assign(P, o); },
    resetPulse() { P.t = 0; P.hold = 0; },
    pulseVisible(o, dur = 0.8) { gsap.to(P, { visible: o, duration: reduced ? 0 : dur }); },
    fault(i) { P.fault = i; P.t = 0; P.hold = 0; if (i !== null) P.speed = 0.14; else P.speed = 0.085; },
    setNodeStates(arr) { manual = arr; },
    labels(on) { labelsOn = on; },
    orbitEnabled(on) { orbit.on = on; },
    nodeClickable(on, cb) { nodeClickable = on; onNode = cb; canvas.style.cursor = ''; },
    pause(p) { paused = p; },
    morph(to, dur = 2.4) { // 0 = chain, 1 = constellation
      if (to === M.m && !gsap.isTweening(M)) return;
      inst.visible = hub.visible = true; armLines.forEach(l => (l.visible = true));
      gsap.to(M, { m: to, duration: reduced ? 0 : dur, ease: 'power3.inOut', onUpdate: layoutConstellation,
        onComplete: () => { if (to === 0) { inst.visible = hub.visible = false; armLines.forEach(l => (l.visible = false)); } } });
    },
    faceCategory(c) { // turn the constellation so this category points to the right of the screen
      if (!c) { if (!R.free) { R.acc = inst.rotation.y; R.free = true; } return; }
      let t = (cats.indexOf(c) / cats.length) * Math.PI * 2; const cur = inst.rotation.y; t += Math.round((cur - t) / (Math.PI * 2)) * Math.PI * 2;
      R.y = cur; R.free = false; gsap.to(R, { y: t, duration: reduced ? 0 : 1.8, ease: 'power3.inOut' });
    },
    focusCategory(c) { M.focusCat = c; layoutConstellation(); },
    onTool(cb) { onTool = cb; },
    robot(on, dur = 1.4) { if (on) RB.t0 = time; gsap.to(RB, { s: on ? 1 : 0, duration: reduced ? 0 : dur, ease: on ? 'back.out(1.5)' : 'power2.in', overwrite: 'auto' }); },
    robotMood(c, talk = 0) { RB.moodTo.set(c); gsap.to(RB, { talk, duration: 0.3 }); },
    robotWave(on) { gsap.to(RB, { wave: on ? 1 : 0, duration: reduced ? 0 : 0.5 }); },
    cats, perCat,
    exposure(e, dur = 1) { gsap.to(bloom, { strength: e, duration: dur }); },
    dispose() { cancelAnimationFrame(raf); window.removeEventListener('resize', resize); renderer.dispose(); composer.dispose?.(); },
  };
  return api;
}
