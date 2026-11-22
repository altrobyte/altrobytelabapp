// The VR ghost (22 Nov 2026, founder: "make a ghost which interacts with the viewer"). It knows where the viewer looks:
// it creeps closer while unseen, dodges when it is on screen, freezes when stared at, and is caught by a steady look or a
// tap. A look-only catch means it also works in a phone headset with no touch. Its sound comes from where it really is.
export const CATCH_GOAL = 5;
const GAZE_NEEDED = .85, BOO_AT = 1.05, FAR = 6;
const TAUNTS = ['Psst... peeche dekho!', 'Mujhe dhoondo!', 'Main yahin hoon...', 'Boo aane wala hai!', 'Itna darr gaye?'];
const SEEN = ['Mat dekho mujhe!', 'Arre, pakad liya?', 'Nazar hatao!'];

export function makeGhost(THREE, scene, camera, ui) {
  const group = new THREE.Group(); group.visible = false; scene.add(group);
  const skin = new THREE.MeshStandardMaterial({ color: 0xeafcff, emissive: 0x7fe9ff, emissiveIntensity: .55, roughness: .4, transparent: true, opacity: .9 });
  const profile = [];
  for (let i = 0; i <= 12; i++) { const a = i / 12 * Math.PI / 2; profile.push(new THREE.Vector2(Math.sin(a) * .42 + .0001, .2 + Math.cos(a) * .42)); }
  for (let i = 1; i <= 8; i++) profile.push(new THREE.Vector2(.42 + i * .012, .2 - i * .095));
  const bodyGeo = new THREE.LatheGeometry(profile, 40), base = bodyGeo.attributes.position.array.slice();
  const body = new THREE.Mesh(bodyGeo, skin); group.add(body);
  const dark = new THREE.MeshBasicMaterial({ color: 0x07131a }), white = new THREE.MeshBasicMaterial({ color: 0xffffff });
  const eye = x => { const e = new THREE.Mesh(new THREE.SphereGeometry(.085, 18, 14), dark); e.position.set(x, .36, .365); e.scale.z = .55; const p = new THREE.Mesh(new THREE.SphereGeometry(.027, 10, 8), white); p.position.set(.022, .026, .08); e.add(p); group.add(e); return e; };
  const eyes = [eye(-.15), eye(.15)];
  const mouth = new THREE.Mesh(new THREE.SphereGeometry(.06, 16, 12), dark); mouth.position.set(0, .17, .405); mouth.scale.z = .35; group.add(mouth);
  const blushMat = new THREE.MeshBasicMaterial({ color: 0xff8fa8, transparent: true, opacity: 0 });
  [-.25, .25].forEach(x => { const b = new THREE.Mesh(new THREE.SphereGeometry(.05, 10, 8), blushMat); b.position.set(x, .24, .325); b.scale.set(1.3, .65, .3); group.add(b); });
  const arm = x => { const a = new THREE.Mesh(new THREE.SphereGeometry(.09, 14, 12), skin); a.position.set(x, .08, .22); group.add(a); return a; };
  const arms = [arm(-.43), arm(.43)];
  const glow = new THREE.PointLight(0x8feeff, 7, 7, 1.6); group.add(glow);

  const N = 70, pPos = new Float32Array(N * 3), pVel = [];
  const pGeo = new THREE.BufferGeometry(); pGeo.setAttribute('position', new THREE.BufferAttribute(pPos, 3));
  const puff = new THREE.Points(pGeo, new THREE.PointsMaterial({ color: 0xbff6ff, size: .07, transparent: true, opacity: 0, depthWrite: false })); puff.visible = false; puff.frustumCulled = false; scene.add(puff);

  const f = new THREE.Vector3(), to = new THREE.Vector3(), P = new THREE.Vector3(), S = new THREE.Vector3(), sphere = new THREE.Sphere(new THREE.Vector3(), .62);
  const G = { on: false, state: 'off', caught: 0, boos: 0, az: 0, dist: FAR, y: 0, gaze: 0, timer: 0, side: 1, talk: 0, t: 0, muted: false };
  let audio = null;

  function setAudio() {
    if (audio || !(window.AudioContext || window.webkitAudioContext)) return;
    try {
      const ctx = new (window.AudioContext || window.webkitAudioContext)(), o = ctx.createOscillator(), l = ctx.createOscillator(), d = ctx.createGain(), g = ctx.createGain();
      const pan = ctx.createStereoPanner ? ctx.createStereoPanner() : ctx.createGain();
      o.type = 'sine'; o.frequency.value = 205; l.frequency.value = 3.4; d.gain.value = 24; g.gain.value = 0;
      l.connect(d); d.connect(o.frequency); o.connect(g); g.connect(pan); pan.connect(ctx.destination); o.start(); l.start();
      audio = { ctx, o, g, pan };
    } catch { audio = null; }
  }
  function blip(from, end, time, type, vol) {
    if (!audio || G.muted) return;
    const c = audio.ctx, o = c.createOscillator(), g = c.createGain(), n = c.currentTime;
    o.type = type; o.frequency.setValueAtTime(from, n); o.frequency.exponentialRampToValueAtTime(end, n + time);
    g.gain.setValueAtTime(vol, n); g.gain.exponentialRampToValueAtTime(.001, n + time); o.connect(g); g.connect(c.destination); o.start(n); o.stop(n + time);
  }
  const lookYaw = () => { camera.getWorldDirection(f); return Math.atan2(f.x, -f.z); };
  const wrap = a => Math.atan2(Math.sin(a), Math.cos(a));
  function place() {
    camera.getWorldPosition(P);
    group.position.set(P.x + Math.sin(G.az) * G.dist, P.y + G.y, P.z - Math.cos(G.az) * G.dist);
    group.lookAt(P);
  }
  function spawn() {
    G.state = 'hunt'; G.dist = FAR; G.gaze = 0; G.side = Math.random() < .5 ? -1 : 1;
    G.az = lookYaw() + Math.PI + G.side * (.35 + Math.random() * .5); G.y = -.15 + Math.random() * .45;
    group.visible = true; group.scale.setScalar(1); skin.opacity = .9; blushMat.opacity = 0; place(); ui.ring(0);
    ui.hint('Look around. Stare at the ghost to catch it.'); say(TAUNTS[G.caught % TAUNTS.length], 2.4);
  }
  function say(text, time = 2) { G.talk = time; ui.bubble(text); }
  function caught() {
    G.state = 'poof'; G.timer = 1.15; G.caught++; group.visible = false; ui.ring(0); ui.bubble('');
    for (let i = 0; i < N; i++) {
      pPos[i * 3] = group.position.x; pPos[i * 3 + 1] = group.position.y + .2; pPos[i * 3 + 2] = group.position.z;
      pVel[i] = new THREE.Vector3(Math.random() - .5, Math.random() - .35, Math.random() - .5).normalize().multiplyScalar(.7 + Math.random() * 1.6);
    }
    pGeo.attributes.position.needsUpdate = true; puff.visible = true; puff.material.opacity = 1;
    blip(420, 1500, .3, 'triangle', .22); ui.count(G.caught, G.boos); ui.hint(G.caught >= CATCH_GOAL ? 'You did it!' : `Caught! ${CATCH_GOAL - G.caught} more to go.`);
  }
  function boo() {
    G.state = 'boo'; G.timer = .95; G.boos++; G.gaze = 0; ui.ring(0); ui.flash(); ui.count(G.caught, G.boos); ui.hint('BOO! Keep looking around.');
    say('BOOOO!', .9); blip(620, 60, .6, 'sawtooth', .3); try { navigator.vibrate?.([120, 50, 160]); } catch {}
  }
  function win() {
    G.state = 'won'; G.dist = 3; G.az = lookYaw(); G.y = 0; group.visible = true; ui.bubble('Theek hai, aap jeet gaye!'); ui.won(G.boos);
  }
  function waveBody(t, scared) {
    const a = bodyGeo.attributes.position, amp = scared ? .05 : .03;
    for (let i = 0; i < a.count; i++) {
      const x = base[i * 3], y = base[i * 3 + 1], z = base[i * 3 + 2];
      if (y > .15) continue;
      const k = (.15 - y) / .8, ang = Math.atan2(z, x), w = 1 + Math.sin(ang * 7 + t * 5) * amp * 3 * k;
      a.setXYZ(i, x * w, y + Math.sin(ang * 7 + t * 5) * .045 * k, z * w);
    }
    a.needsUpdate = true;
  }
  function animate(dt, aimed, inView) {
    const t = G.t, scared = aimed || G.state === 'boo';
    waveBody(t, scared);
    body.position.y = Math.sin(t * 2.3) * .05;
    const shake = aimed ? Math.sin(t * 58) * .018 : 0; group.position.x += shake;
    arms[0].position.y = .08 + Math.sin(t * 4) * .05 + (scared ? .24 : 0); arms[1].position.y = .08 - Math.sin(t * 4) * .05 + (scared ? .24 : 0);
    const big = G.state === 'boo' ? 2.4 : aimed ? 1.75 : inView ? .85 : 1; mouth.scale.x += (big - mouth.scale.x) * Math.min(1, dt * 12); mouth.scale.y += ((G.state === 'boo' ? 2.8 : big) - mouth.scale.y) * Math.min(1, dt * 12);
    const blink = (t % 3.3) < .12 ? .08 : aimed ? 1.25 : 1; eyes.forEach(e => e.scale.y += (blink - e.scale.y) * Math.min(1, dt * 22));
    blushMat.opacity += ((aimed ? .85 : 0) - blushMat.opacity) * Math.min(1, dt * 7);
  }
  function arrow(inView) {
    if (!group.visible || inView || G.state !== 'hunt') return ui.arrow(null);
    S.copy(group.position).applyMatrix4(camera.matrixWorldInverse);
    ui.arrow(Math.atan2(S.x, S.y === 0 ? .001 : S.y));
  }
  function sound() {
    if (!audio) return;
    const near = G.state === 'hunt' && !G.muted ? Math.min(.16, .55 / (G.dist * G.dist + .8)) : 0, n = audio.ctx.currentTime;
    audio.g.gain.setTargetAtTime(near, n, .08); audio.o.frequency.setTargetAtTime(165 + (FAR - G.dist) * 22, n, .15);
    if (audio.pan.pan) { S.copy(group.position).applyMatrix4(camera.matrixWorldInverse); audio.pan.pan.setTargetAtTime(Math.max(-1, Math.min(1, S.x / (Math.abs(S.z) + .8))), n, .06); }
  }

  return {
    start() { Object.assign(G, { on: true, caught: 0, boos: 0, t: 0 }); setAudio(); audio?.ctx.resume?.(); ui.count(0, 0); ui.sound(G.muted); spawn(); },
    stop() { G.on = false; G.state = 'off'; group.visible = false; puff.visible = false; ui.bubble(''); ui.arrow(null); ui.ring(0); if (audio) { const c = audio.ctx; audio = null; c.close().catch(() => {}); } },
    button() { if (G.state === 'won') { Object.assign(G, { caught: 0, boos: 0 }); ui.count(0, 0); ui.closeWon(); ui.sound(G.muted); spawn(); return; } G.muted = !G.muted; ui.sound(G.muted); },
    tap(ray) {
      if (G.state !== 'hunt') return false;
      sphere.center.copy(group.position); sphere.center.y += .2;
      if (ray.ray.intersectsSphere(sphere)) { caught(); return true; }
      return false;
    },
    update(dt) {
      if (!G.on) return;
      G.t += dt; camera.updateMatrixWorld(); camera.getWorldPosition(P); camera.getWorldDirection(f);
      if (puff.visible) {
        for (let i = 0; i < N; i++) { pPos[i * 3] += pVel[i].x * dt; pPos[i * 3 + 1] += pVel[i].y * dt; pPos[i * 3 + 2] += pVel[i].z * dt; }
        pGeo.attributes.position.needsUpdate = true; puff.material.opacity = Math.max(0, puff.material.opacity - dt * 1.1); if (puff.material.opacity <= 0) puff.visible = false;
      }
      if (G.talk > 0 && (G.talk -= dt) <= 0) ui.bubble('');
      if (G.state === 'poof') { if ((G.timer -= dt) <= 0) { G.caught >= CATCH_GOAL ? win() : spawn(); } sound(); return; }
      if (G.state === 'boo') {
        G.az = lookYaw(); G.dist = .82; G.y = -.32; place(); animate(dt, false, true); ui.place(group.position);
        if ((G.timer -= dt) <= 0) spawn();
        sound(); arrow(true); return;
      }
      if (G.state === 'won') { G.y = Math.sin(G.t * 2) * .12; place(); group.rotation.z = Math.sin(G.t * 3) * .12; animate(dt, false, true); ui.place(group.position); sound(); ui.arrow(null); return; }

      to.copy(group.position).sub(P); const real = to.length(); to.normalize();
      const ang = Math.acos(Math.max(-1, Math.min(1, f.dot(to)))), cone = Math.max(THREE.MathUtils.degToRad(8), Math.atan(.55 / real));
      S.copy(group.position).project(camera); const inView = S.z < 1 && Math.abs(S.x) < 1 && Math.abs(S.y) < 1 && f.dot(to) > 0, aimed = inView && ang < cone;
      const speed = .58 + G.caught * .15;
      if (aimed) {
        G.gaze += dt; if (G.gaze < dt * 1.5) say(SEEN[G.caught % SEEN.length], 1.3);
        ui.ring(Math.min(1, G.gaze / GAZE_NEEDED)); ui.hint('Keep looking... it is freezing!');
        if (G.gaze >= GAZE_NEEDED) { caught(); sound(); return; }
      } else {
        G.gaze = Math.max(0, G.gaze - dt * 1.6); ui.ring(Math.min(1, G.gaze / GAZE_NEEDED));
        if (inView) {
          G.az = wrap(G.az + G.side * (.16 + G.caught * .11) * dt);
          if (G.caught > 0 && ang < cone * 2.4) G.side = Math.sign(wrap(G.az - lookYaw())) || G.side;
        } else {
          G.dist -= speed * dt;
          G.az = wrap(G.az + wrap(lookYaw() + Math.PI - G.az) * dt * .22);
          if (G.talk <= 0 && Math.random() < dt * .16) say(TAUNTS[Math.floor(Math.random() * TAUNTS.length)], 2);
          if (G.dist < BOO_AT) { boo(); sound(); return; }
        }
      }
      place(); animate(dt, aimed, inView); if (inView) ui.place(group.position); arrow(inView); sound(); ui.dist(G.dist);
    },
    state: () => ({ state: G.state, caught: G.caught, boos: G.boos, dist: G.dist }),
    position: () => group.position,
  };
}
