// The MR robot (22 Nov 2026, founder: "an example like the ghost in MR, something with robotics"). A small rover stands on
// the learner's real floor. Tap a power cell and it senses, plans and acts: drives there, grips it with its arm and brings
// it to the dock. It looks at the viewer, waves when looked at, backs off when they come too close, and obeys an emergency stop.
export const CELL_GOAL = 3;
const LOOK_TO_WAVE = 1, TOO_CLOSE = .62;

export function makeRobot(THREE, scene, camera, ui) {
  const world = new THREE.Group(); world.visible = false; scene.add(world);
  const mat = (color, o = {}) => new THREE.MeshStandardMaterial({ color, roughness: .45, metalness: .3, ...o });
  const box = (w, h, d, m, x, y, z, parent) => { const b = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), m); b.position.set(x, y, z); parent.add(b); return b; };

  const bot = new THREE.Group(); world.add(bot);
  box(.26, .1, .32, mat(0xff9a3d), 0, .105, 0, bot); box(.2, .03, .24, mat(0x24404b), 0, .17, -.01, bot);
  const wheels = [[-.155, .1], [.155, .1], [-.155, -.1], [.155, -.1]].map(([x, z]) => {
    const w = new THREE.Group(); w.position.set(x, .06, z);
    const t = new THREE.Mesh(new THREE.CylinderGeometry(.06, .06, .045, 18), mat(0x182a31)); t.rotation.z = Math.PI / 2; w.add(t);
    box(.05, .022, .09, mat(0xd8e2e5), 0, 0, 0, w); bot.add(w); return w;
  });
  const head = new THREE.Group(); head.position.set(0, .245, -.05); bot.add(head);
  box(.17, .105, .12, mat(0xe9f1f3), 0, 0, 0, head); box(.135, .07, .012, new THREE.MeshBasicMaterial({ color: 0x0b1c24 }), 0, 0, .062, head);
  const eyeMat = new THREE.MeshBasicMaterial({ color: 0x4fe8ff });
  const eyes = [-.035, .035].map(x => { const e = new THREE.Mesh(new THREE.SphereGeometry(.015, 12, 10), eyeMat); e.position.set(x, .003, .07); head.add(e); return e; });
  box(.008, .06, .008, mat(0x8fa3aa), 0, .08, 0, head);
  const lampMat = new THREE.MeshBasicMaterial({ color: 0x43e08a }); const lamp = new THREE.Mesh(new THREE.SphereGeometry(.017, 10, 8), lampMat); lamp.position.set(0, .115, 0); head.add(lamp);
  const beam = new THREE.Mesh(new THREE.ConeGeometry(.11, .42, 22, 1, true), new THREE.MeshBasicMaterial({ color: 0x4fe8ff, transparent: true, opacity: .13, side: THREE.DoubleSide, depthWrite: false }));
  beam.rotation.x = -Math.PI / 2; beam.position.set(0, .11, .37); beam.visible = false; bot.add(beam);
  const shoulder = new THREE.Group(); shoulder.position.set(0, .18, .1); bot.add(shoulder);
  box(.035, .035, .17, mat(0x2bb3bd), 0, 0, .085, shoulder);
  const grip = new THREE.Group(); grip.position.set(0, 0, .18); shoulder.add(grip);
  const fingers = [-1, 1].map(s => box(.012, .025, .07, mat(0xd8e2e5), s * .035, 0, .03, grip));

  const dock = new THREE.Group(); world.add(dock);
  const pad = new THREE.Mesh(new THREE.CylinderGeometry(.24, .24, .012, 36), mat(0x153540)); pad.position.y = .006; dock.add(pad);
  const ringMat = new THREE.MeshBasicMaterial({ color: 0x4fcb85 }); const ring = new THREE.Mesh(new THREE.TorusGeometry(.22, .011, 8, 44), ringMat); ring.rotation.x = Math.PI / 2; ring.position.y = .016; dock.add(ring);

  const cellMat = () => new THREE.MeshStandardMaterial({ color: 0xffd24d, emissive: 0xffb300, emissiveIntensity: .8, roughness: .35 });
  const cells = [0, 1, 2].map(() => {
    const c = new THREE.Group(), m = new THREE.Mesh(new THREE.CylinderGeometry(.038, .038, .1, 16), cellMat()); m.position.y = .05; c.add(m);
    const cap = new THREE.Mesh(new THREE.CylinderGeometry(.015, .015, .016, 10), mat(0xe5ecee)); cap.position.y = .108; c.add(cap);
    const halo = new THREE.Mesh(new THREE.TorusGeometry(.085, .006, 6, 28), new THREE.MeshBasicMaterial({ color: 0xffe07a })); halo.rotation.x = Math.PI / 2; halo.position.y = .01; c.add(halo);
    c.userData.halo = halo; world.add(c); return c;
  });

  const R = { on: false, state: 'off', collected: 0, charge: 40, stopped: false, target: null, cell: null, carry: null, timer: 0, heading: 0, look: 0, waveCool: 0, wave: 0, t: 0, scale: 1, y: 0, backing: 0, talk: 0, cause: '' };
  const P = new THREE.Vector3(), to = new THREE.Vector3(), Q = new THREE.Vector3(), hitS = new THREE.Sphere(), floor = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0), F = new THREE.Vector3();
  const wrap = a => Math.atan2(Math.sin(a), Math.cos(a));
  const say = (t, s = 2) => { R.talk = s; ui.bubble(t); };
  const stats = text => ui.stats(R.collected, R.charge, text);
  const status = (hint, text) => { ui.hint(hint); stats(text); };

  function setState(s) { R.state = s; beam.visible = s === 'drive' || s === 'bring'; }
  function layout(at) {
    camera.getWorldPosition(P); const k = R.scale, base = Math.atan2(P.x - at.x, P.z - at.z);
    world.position.copy(at); world.scale.setScalar(k); dock.position.set(0, 0, 0); bot.position.set(0, 0, 0);
    R.heading = base; bot.rotation.y = base;
    [[-1.35, .62], [1.35, .62], [Math.PI, .56]].forEach(([a, r], i) => { const c = cells[i]; world.add(c); c.visible = true; c.scale.setScalar(1); c.rotation.set(0, 0, 0); c.position.set(Math.sin(base + a) * r, 0, Math.cos(base + a) * r); c.userData.done = false; });
    shoulder.rotation.x = -.75;
  }
  function pickCell(c) {
    R.cell = c; R.target = c.position.clone(); setState('drive'); status('SENSE: cell found. THINK: shortest path. ACT: driving.', 'Driving');
    say('Mil gaya! Ja raha hoon', 1.5);
  }
  function drive(dt, reach) {
    to.copy(R.target).sub(bot.position); to.y = 0; const d = to.length();
    if (d <= reach) return true;
    const want = Math.atan2(to.x, to.z), diff = wrap(want - R.heading); R.heading = wrap(R.heading + Math.sign(diff) * Math.min(Math.abs(diff), 4 * dt)); bot.rotation.y = R.heading;
    if (Math.abs(diff) < .4) { const v = Math.min(.42 * dt, d - reach + .001); bot.position.x += Math.sin(R.heading) * v; bot.position.z += Math.cos(R.heading) * v; wheels.forEach(w => { w.rotation.x += v / .06; }); }
    return false;
  }
  function finish() {
    setState('win'); ui.hint('Mission complete!'); stats('Mission done'); say('Mission complete!', 3); ringMat.color.setHex(0xffd24d);
    ui.won();
  }
  function headAt(dt, yawTo) {
    const d = THREE.MathUtils.clamp(wrap(yawTo - R.heading), -1.25, 1.25);
    head.rotation.y += (d - head.rotation.y) * Math.min(1, dt * 7);
  }

  return {
    start(at, scale = 1) {
      Object.assign(R, { on: true, collected: 0, charge: 40, stopped: false, target: null, cell: null, carry: null, look: 0, waveCool: 1.5, wave: 0, t: 0, scale, y: at.y, backing: 0 });
      world.visible = true; ringMat.color.setHex(0x4fcb85); lampMat.color.setHex(0x43e08a); eyeMat.color.setHex(0x4fe8ff); head.rotation.set(0, 0, 0); floor.constant = -at.y;
      layout(at); setState('idle'); ui.stop(false); status('Tap a glowing power cell to give the robot work.', 'Ready'); say('Hello! Mujhe kaam do', 2.6);
    },
    stop() { R.on = false; setState('off'); world.visible = false; ui.bubble(''); ui.place(null); if (R.carry) { world.attach(R.carry); R.carry = null; } },
    button() {
      if (!R.on) return;
      if (R.state === 'win') { const at = world.position.clone(); this.stop(); this.start(at, R.scale); ui.closeWon(); return; }
      R.stopped = !R.stopped; ui.stop(R.stopped); lampMat.color.setHex(R.stopped ? 0xff3b30 : 0x43e08a); eyeMat.color.setHex(R.stopped ? 0xff5a4d : 0x4fe8ff); beam.visible = !R.stopped && (R.state === 'drive' || R.state === 'bring');
      if (R.stopped) { status('Emergency stop: every motor is off. Real robots must have this.', 'STOPPED'); say('STOP! Ruk gaya', 1.6); }
      else { status('Running again.', R.state === 'idle' ? 'Ready' : 'Driving'); say('Chalo, wapas kaam par', 1.4); }
    },
    tap(ray) {
      if (!R.on || R.stopped) return false;
      world.updateMatrixWorld(true);
      if (R.state === 'idle') {
        for (const c of cells) {
          if (!c.visible || c.userData.done) continue;
          c.getWorldPosition(Q); Q.y += .05 * R.scale; hitS.set(Q, .17 * R.scale);
          if (ray.ray.intersectsSphere(hitS)) { pickCell(c); return true; }
        }
        bot.getWorldPosition(Q); Q.y += .14 * R.scale; hitS.set(Q, .22 * R.scale);
        if (ray.ray.intersectsSphere(hitS)) { R.wave = 1.3; R.waveCool = 3; say('Haan boss? Cell par tap karo', 1.8); return true; }
        if (ray.ray.intersectPlane(floor, F)) {
          world.worldToLocal(F); if (F.length() > 2.4) return false;
          R.cell = null; R.target = F.clone(); setState('go'); status('You gave a target. The robot is driving there.', 'Driving'); return true;
        }
      }
      return false;
    },
    update(dt) {
      if (!R.on) return;
      R.t += dt; if (R.talk > 0 && (R.talk -= dt) <= 0) ui.bubble('');
      bot.getWorldPosition(Q); Q.y += .28 * R.scale; ui.place(Q);
      cells.forEach((c, i) => { if (c.visible && c !== R.carry) { c.userData.halo.scale.setScalar(1 + Math.sin(R.t * 4 + i) * .22); c.position.y = 0; } });
      ring.scale.setScalar(1 + Math.sin(R.t * 2.5) * .025);
      eyes.forEach(e => { e.scale.y = (R.t % 3.1) < .11 ? .12 : 1; });
      if (R.stopped) return;

      camera.getWorldPosition(P); const local = world.worldToLocal(P.clone()); to.copy(local).sub(bot.position); to.y = 0;
      const realDist = camera.getWorldPosition(F).distanceTo(bot.getWorldPosition(Q)); headAt(dt, Math.atan2(to.x, to.z));
      camera.getWorldDirection(F); Q.sub(camera.getWorldPosition(new THREE.Vector3())).normalize();
      const looked = F.dot(Q) > .972;
      R.waveCool = Math.max(0, R.waveCool - dt);
      if (R.state === 'idle') {
        R.look = looked ? R.look + dt : 0;
        if (R.look >= LOOK_TO_WAVE && R.waveCool <= 0) { R.wave = 1.5; R.waveCool = 6; R.look = 0; say('Mujhe dekh rahe ho? Hi!', 1.8); }
        if (realDist < TOO_CLOSE * R.scale && R.backing <= 0) { R.backing = .8; say('Itna paas mat aao!', 1.5); }
        if (R.backing > 0) { R.backing -= dt; const a = Math.atan2(to.x, to.z), v = .32 * dt; bot.position.x -= Math.sin(a) * v; bot.position.z -= Math.cos(a) * v; wheels.forEach(w => { w.rotation.x -= v / .06; }); }
      }
      if (R.wave > 0) { R.wave -= dt; shoulder.rotation.x = -1.2 + Math.sin(R.t * 13) * .32; if (R.wave <= 0) shoulder.rotation.x = -.75; }

      if (R.state === 'go' && drive(dt, .03)) { setState('idle'); status('Reached. Now tap a power cell.', 'Ready'); }
      if (R.state === 'drive' && drive(dt, .25)) { setState('grab'); R.timer = .75; status('ACT: the arm goes down and the gripper closes.', 'Gripping'); }
      if (R.state === 'grab') {
        R.timer -= dt; const k = 1 - Math.abs(R.timer - .375) / .375; shoulder.rotation.x = -.75 + 1.25 * k; fingers.forEach((f, i) => { f.position.x = (i ? 1 : -1) * (R.timer < .375 ? .025 : .035); });
        if (R.timer <= .375 && !R.carry) { R.carry = R.cell; grip.attach(R.carry); R.carry.position.set(0, -.05, .05); R.carry.rotation.set(0, 0, 0); R.carry.userData.halo.visible = false; }
        if (R.timer <= 0) { shoulder.rotation.x = -.75; R.target = new THREE.Vector3(0, 0, 0); setState('bring'); status('Carrying it back to the dock.', 'Returning'); }
      }
      if (R.state === 'bring' && drive(dt, .07)) { setState('drop'); R.timer = .6; status('Dropping the cell on the charging dock.', 'Dropping'); }
      if (R.state === 'drop') {
        R.timer -= dt; shoulder.rotation.x = -.75 + .9 * (1 - Math.abs(R.timer - .3) / .3);
        if (R.timer <= .3 && R.carry) { const c = R.carry; world.attach(c); c.visible = false; c.userData.done = true; c.userData.halo.visible = true; R.carry = null; R.collected++; R.charge = Math.min(100, R.charge + 20); ui.ping(); stats('Charging'); say(`${R.collected}/${CELL_GOAL} ho gaya!`, 1.4); }
        if (R.timer <= 0) { shoulder.rotation.x = -.75; fingers.forEach((f, i) => { f.position.x = (i ? 1 : -1) * .035; }); if (R.collected >= CELL_GOAL) finish(); else { setState('idle'); status(`${CELL_GOAL - R.collected} more. Tap the next power cell.`, 'Ready'); } }
      }
      if (R.state === 'win') { bot.rotation.y = R.heading + Math.sin(R.t * 3.2) * .5; shoulder.rotation.x = -1.25 + Math.sin(R.t * 10) * .3; }
    },
    state: () => ({ state: R.state, collected: R.collected, charge: R.charge, stopped: R.stopped, x: bot.position.x, z: bot.position.z, carrying: !!R.carry }),
    cellAt: i => { world.updateMatrixWorld(true); return cells[i].getWorldPosition(new THREE.Vector3()); },
    robotAt: () => bot.getWorldPosition(new THREE.Vector3()),
  };
}
