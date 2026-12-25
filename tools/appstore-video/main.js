import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { DRACOLoader } from 'three/examples/jsm/loaders/DRACOLoader.js';
import { RectAreaLightUniformsLib } from 'three/examples/jsm/lights/RectAreaLightUniformsLib.js';
import { T, scene as at, titles, flats, shots, formats } from './timeline.js';
const q = new URLSearchParams(location.search), F = formats[q.get('f') ?? 'header'], { W, H } = F, PT = 3, rad = Math.PI / 180;
const stage = document.getElementById('stage'); stage.style.cssText = `width:${W}px;height:${H}px`;
const load = src => new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error(src)); i.src = src; });

// Flat light screens on both sides.
const flatEls = await Promise.all(flats.map(async f => { const e = document.createElement('div'); e.className = 'flat'; e.append(await load(`/captures/${f.shot}.png`)); e.style.width = f.w + 'px'; stage.append(e); return e; }));

const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(1); renderer.setSize(W, H, false); renderer.setClearColor(0, 0); stage.append(renderer.domElement);
renderer.domElement.style.filter = 'drop-shadow(-30px 60px 70px rgba(0,0,0,.26))';
RectAreaLightUniformsLib.init();
const scene = new THREE.Scene(); scene.environment = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), .04).texture; scene.environmentIntensity = .35;
scene.add(new THREE.HemisphereLight('#ffffff', '#9c9caa', 3.2));
const rect = (color, power, az, el, size) => { const l = new THREE.RectAreaLight(color, power, size, size), a = az * rad, e = el * rad; l.position.set(Math.sin(a) * Math.cos(e) * 10, Math.sin(e) * 10, Math.cos(a) * Math.cos(e) * 10); l.lookAt(0, 0, 0); scene.add(l); };
rect('#e9f0ff', 3, 70, 10, 6); rect('#e9f0ff', 3, -70, 10, 6); rect('#ffffff', 6, 150, 25, 4); rect('#ffffff', 6, -150, 25, 4); rect('#ffffff', 4, -20, 60, 6);

const bars = { dark: await load('/captures/dark/log.png') }; // clean status bar, without the list showing through
const images = {};
for (const s of shots) images[s.id] = await Promise.all(Array.from({ length: s.n ?? 1 }, (_, i) => load(s.n ? `/seq/${s.id}/${String(i + 1).padStart(4, '0')}.jpg` : `/captures/${s.src}.png`)));
const cv = document.createElement('canvas'); cv.width = 1206; cv.height = 2622; const g = cv.getContext('2d');
const base = document.createElement('canvas'); base.width = 1206; base.height = 2622; const bg = base.getContext('2d');
const mk = c => { const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = renderer.capabilities.getMaxAnisotropy(); return t; };
const tex = mk(cv), btex = mk(base);
function island() {
  g.fillStyle = '#000'; g.beginPath(); g.roundRect(138.5 * PT, 14 * PT, 125 * PT, 37 * PT, 18.5 * PT); g.fill();
  g.strokeStyle = 'rgba(255,255,255,.17)'; g.lineWidth = 2.5; g.stroke();
  const l = g.createRadialGradient(243 * PT, 31.5 * PT, 2, 244 * PT, 32.5 * PT, 7 * PT); l.addColorStop(0, '#2b3a66'); l.addColorStop(.35, '#131a30'); l.addColorStop(.8, '#07090f'); l.addColorStop(1, '#000');
  g.fillStyle = l; g.beginPath(); g.arc(244 * PT, 32.5 * PT, 6.2 * PT, 0, 7); g.fill();
}
const rr = (w, h, r) => { const s = new THREE.Shape(), x = -w / 2, y = -h / 2; s.moveTo(x + r, y); s.lineTo(x + w - r, y); s.absarc(x + w - r, y + r, r, -Math.PI / 2, 0); s.lineTo(x + w, y + h - r); s.absarc(x + w - r, y + h - r, r, 0, Math.PI / 2); s.lineTo(x + r, y + h); s.absarc(x + r, y + h - r, r, Math.PI / 2, Math.PI); s.lineTo(x, y + r); s.absarc(x + r, y + r, r, Math.PI, Math.PI * 1.5); return new THREE.ShapeGeometry(s, 48); };
const uvs = (geo, fn) => { const p = geo.attributes.position, u = geo.attributes.uv; for (let i = 0; i < p.count; i++) u.setXY(i, ...fn(p.getX(i), p.getY(i))); return geo; };
function soft(color, w, h, r, blur) {
  const S = 120, e = document.createElement('canvas'); e.width = (w + blur * 4) * S; e.height = (h + blur * 4) * S;
  const x = e.getContext('2d'); x.filter = `blur(${blur * S}px)`; x.fillStyle = color; x.beginPath(); x.roundRect(blur * 2 * S, blur * 2 * S, w * S, h * S, r * S); x.fill();
  return new THREE.Mesh(new THREE.PlaneGeometry(w + blur * 4, h + blur * 4), new THREE.MeshBasicMaterial({ map: mk(e), transparent: true, depthWrite: false, toneMapped: false }));
}
const grp = new THREE.Group(); scene.add(grp);
const model = (await new GLTFLoader().setDRACOLoader(new DRACOLoader().setDecoderPath('/draco/')).loadAsync('/models/iphone.glb')).scene; model.rotation.y = Math.PI;
{ const b = new THREE.Box3().setFromObject(model), s = b.getSize(new THREE.Vector3()), c = b.getCenter(new THREE.Vector3()), k = 6.3 / s.y; model.scale.multiplyScalar(k); model.position.copy(c.multiplyScalar(-k)); grp.add(model); grp.updateMatrixWorld(true); }
let D; window.parts = [];
model.traverse(m => {
  if (!m.isMesh) return;
  { const x = new THREE.Box3().setFromObject(m), s = x.getSize(new THREE.Vector3()), o = x.getCenter(new THREE.Vector3()); window.parts.push([m.name, m.material.name, s.toArray().map(n => +n.toFixed(2)), o.toArray().map(n => +n.toFixed(2))].join(' ')); }
  if (m.material.name === 'PaletteMaterial004') m.visible = false; // no logo on the back
  if (['dxCVrUCvYhjVxqy', 'eShKpuMNVJTRrgg'].includes(m.material.name)) { m.material.color.set('#292a2d'); m.material.map = null; m.material.metalness = .75; m.material.roughness = .5; m.material.roughnessMap = null; }
  if (m.material.name === 'pIJKfZsazmcpEiU') { const x = new THREE.Box3().setFromObject(m), s = x.getSize(new THREE.Vector3()), o = x.getCenter(new THREE.Vector3()); D = { w: s.x, h: s.y, x: o.x, y: o.y, z: x.max.z }; m.visible = false; }
});
const u = D.w / 402, v = D.h / 874;
const disp = new THREE.Mesh(uvs(rr(D.w, D.h, .33), (x, y) => [x / D.w + .5, y / D.h + .5]), new THREE.MeshBasicMaterial({ map: btex, toneMapped: false })); disp.position.set(D.x, D.y, D.z + .002); grp.add(disp);
const lifts = {};
function lift(id, l) {
  const [x, y, w, h] = l.r, gw = w * u, gh = h * v, gr = Math.min(l.rad * u, gh / 2 - .001), p = new THREE.Group();
  const sh = soft('#000', gw, gh, gr, .16), gl = soft(l.glow, gw, gh, gr, .12);
  gl.position.z = -.03; sh.renderOrder = 1; gl.renderOrder = 2;
  const edge = new THREE.Mesh(rr(gw + .02, gh + .02, gr + .01), new THREE.MeshBasicMaterial({ color: new THREE.Color('#fff').lerp(new THREE.Color(l.glow), .5), transparent: true, toneMapped: false })); edge.position.z = -.004; edge.renderOrder = 3;
  const face = new THREE.Mesh(uvs(rr(gw, gh, gr), (px, py) => [(x + (px / gw + .5) * w) / 402, 1 - (y + (.5 - py / gh) * h) / 874]), new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, transparent: true })); face.renderOrder = 4;
  p.add(sh, gl, edge, face); grp.add(p); return lifts[id] = { p, sh, gl, edge, l, home: [D.x + (x + w / 2 - 201) * u, D.y + (437 - y - h / 2) * v] };
}

const ttl = titles.map(t => { const e = document.createElement('div'); e.className = 'ttl'; e.innerHTML = t.html.split('\n').map(line => `<div>${line.split('|').map(w => w.startsWith('#') ? `<span class="pill" style="background:${w.slice(0, 7)}">${w.slice(7)}</span>` : `<span>${w}</span>`).join('')}</div>`).join(''); e.style.fontSize = F.font * (t.scale ?? 1) + 'px'; stage.append(e); return e; });
const tap = document.createElement('div');
const cam = new THREE.OrthographicCamera(); cam.position.z = 40;

window.duration = T;
window.seek = async t => {
  const s = at(t, F);
  g.globalAlpha = 1;
  s.screens.forEach(([id, i, a], k) => { const set = images[id]; g.globalAlpha = k ? a : 1; g.drawImage(set[Math.min(set.length - 1, Math.max(0, i))], 0, 0, 1206, 2622); }); g.globalAlpha = 1; if (s.screens[0][0] !== 'map') g.drawImage(bars.dark, 0, 0, 1206, 174, 0, 0, 1206, 174); if (s.dim) { g.fillStyle = `rgba(0,0,0,${.45 * s.dim})`; g.fillRect(0, 0, 1206, 174); } island();
  bg.drawImage(cv, 0, 0);
  for (const [id, l] of Object.entries(s.lifts)) {
    const o = lifts[id] ?? lift(id, l), k = l.k; o.p.visible = k > .002; if (!o.p.visible) continue;
    const [x, y, w, h] = l.r; if (l.hole) { bg.globalAlpha = Math.min(1, k * 4); bg.fillStyle = l.hole; bg.beginPath(); bg.roundRect((x - 1) * PT, (y - 1) * PT, (w + 2) * PT, (h + 2) * PT, l.rad * PT); bg.fill(); bg.globalAlpha = 1; }
    o.p.position.set(o.home[0] + (l.dx ?? 0) * k, o.home[1], D.z + .004 + l.z * k); o.p.scale.setScalar(1 + (l.s - 1) * k - (l.press ?? 0) * .05);
    o.sh.position.set(0, -.1 * k, -l.z * k * .5); o.sh.material.opacity = .75 * k; o.gl.material.opacity = .5 * k; o.edge.material.opacity = .6 * k;
  }
  for (const id in lifts) if (!s.lifts[id]) lifts[id].p.visible = false;
  // Touch point, drawn on the screen so it follows the phone's angle.
  if (s.touch?.a > 0) { for (const c of [g, bg]) { c.fillStyle = `rgba(255,255,255,${.42 * s.touch.a})`; c.strokeStyle = `rgba(255,255,255,${.7 * s.touch.a})`; c.lineWidth = 4; c.beginPath(); c.arc(s.touch.x * PT, s.touch.y * PT, s.touch.r * PT, 0, 7); c.fill(); c.stroke(); } }
  tex.needsUpdate = btex.needsUpdate = true;
  const p = s.phone, k = p.h / 6.3; Object.assign(cam, { left: -p.x / k, right: (W - p.x) / k, top: p.y / k, bottom: (p.y - H) / k, near: .1, far: 100 }); cam.updateProjectionMatrix();
  grp.rotation.set(p.pitch * rad, p.yaw * rad, 0, 'XYZ'); renderer.render(scene, cam);
  flats.forEach((f, i) => { const [x, y, o] = f.at(t, F, s); flatEls[i].style.transform = `translate3d(${x}px,${y}px,0)`; });
  titles.forEach((ti, i) => { const e = ttl[i], x = ti.side(F); Object.assign(e.style, { left: x + 'px', top: F.safe[1] + 'px', height: F.safe[3] + 'px' });
    [...e.querySelectorAll('span')].forEach((w, n) => { const [o, b, sc] = ti.word(t, n); w.style.opacity = o; w.style.filter = b > .05 ? `blur(${b}px)` : 'none'; w.style.transform = sc === 1 ? 'none' : `scale(${sc})`; }); });
  await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
};
await document.fonts.ready; await window.seek(0); window.ready = true;
