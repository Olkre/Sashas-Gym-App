import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { DRACOLoader } from 'three/examples/jsm/loaders/DRACOLoader.js';
import { RectAreaLightUniformsLib } from 'three/examples/jsm/lights/RectAreaLightUniformsLib.js';
import { cards } from './cards.js';
import { layers } from './layers.js';

const W = 1320, H = 2868, SS = 2, PT = 3; // supersample; capture pixels per point
const q = new URLSearchParams(location.search);
const c = cards.find(x => x.id === q.get('id')) ?? cards[0];
const root = document.getElementById('card');
root.style.setProperty('--bg', c.bg); root.style.setProperty('--hi', c.hi); root.style.setProperty('--sub', c.sub ?? 'rgba(255,255,255,.66)');
const [lc, lx, ly] = c.light;
if (c.pop) await layers(c, root); else { root.className = c.style ?? 'night'; if (c.ink) root.style.setProperty('--ink', c.ink);
if (c.style === 'holo') { root.dataset.n = c.n; }
root.innerHTML = c.style ? `<div class="paper"></div>${c.n ? `<div class="strip"><span>⚡ TRAINING CARD</span><span>Nº SGYM-${c.n}</span></div><div class="mrz" ${c.shot ? "hidden" : ""}>P&lt;SGYM&lt;&lt;${c.id.slice(3).toUpperCase()}&lt;&lt;STRONGER&lt;EVERY&lt;WEEK&lt;&lt;&lt;&lt;&lt;&lt;&lt;&lt;&lt;&lt;&lt;&lt;</div>` : ''}<h1>${c.h}</h1><p>${c.p}</p>${c.bubble ? `<div class="bubble">${c.bubble}</div>` : ''}` : `<div class="light" style="background:
 radial-gradient(ellipse 95% 46% at ${lx}% ${ly}%, ${lc}f2 0%, ${lc}a6 34%, ${lc}40 66%, transparent 100%)"></div>
 <h1>${c.h}</h1><p>${c.p}</p>`;

for (const [src, [x, y, w, h], left, top, width, o] of c.crops ?? []) {
  const s = width / w, e = document.createElement('div'); e.className = 'crop' + (o.shadow ? ' shadow' + o.shadow : '') + (o.blend ? ' blend' : '') + (o.fade ? ' fade' : '');
  const i = new Image(); i.src = `/captures/${src}.png`; await i.decode();
  Object.assign(e.style, { left: left + 'px', top: top + 'px', width: width + 'px', height: h * s + 'px', borderRadius: (o.rad ?? 0) * s + 'px', rotate: (o.rot ?? 0) + 'deg',
    backgroundImage: `url(${i.src})`, backgroundSize: `${402 * s}px ${874 * s}px`, backgroundPosition: `${-x * s}px ${-y * s}px` });
  root.append(e);
}
if (!c.shot) window.ready = true; else await phoneLayer(); }
async function phoneLayer() {
const img = await new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = no; i.src = `/captures/${c.shot}.png`; });
// The simulator leaves the Dynamic Island out of some captures, so draw it at its real size.
const cv = document.createElement('canvas'); cv.width = img.width; cv.height = img.height;
const g = cv.getContext('2d'); g.drawImage(img, 0, 0);
// Clears text that had scrolled under the status bar.
for (const [x, y, w, h] of c.erase ?? []) { g.fillStyle = '#0c0d0f'; g.fillRect(x * PT, y * PT, w * PT, h * PT); }
g.fillStyle = '#000'; g.beginPath(); g.roundRect(138.5 * PT, 14 * PT, 125 * PT, 37 * PT, 18.5 * PT); g.fill();
g.strokeStyle = 'rgba(255,255,255,.17)'; g.lineWidth = 2.5; g.stroke();
const lens = g.createRadialGradient(243 * PT, 31.5 * PT, 2, 244 * PT, 32.5 * PT, 7 * PT);
lens.addColorStop(0, '#2b3a66'); lens.addColorStop(.35, '#131a30'); lens.addColorStop(.8, '#07090f'); lens.addColorStop(1, '#000');
g.fillStyle = lens; g.beginPath(); g.arc(244 * PT, 32.5 * PT, 6.2 * PT, 0, 7); g.fill();

const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(1); renderer.setSize(W * SS, H * SS, false); renderer.setClearColor(0, 0);
renderer.toneMapping = THREE.NoToneMapping;
const tex = new THREE.CanvasTexture(cv); tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = renderer.capabilities.getMaxAnisotropy();
const scene = new THREE.Scene();
const pm = new THREE.PMREMGenerator(renderer); scene.environment = pm.fromScene(new RoomEnvironment(), .04).texture; scene.environmentIntensity = .55;
RectAreaLightUniformsLib.init();
const rect = (color, power, az, el, size) => { const l = new THREE.RectAreaLight(color, power, size, size); const a = az * Math.PI / 180, e = el * Math.PI / 180; l.position.set(Math.sin(a) * Math.cos(e) * 10, Math.sin(e) * 10, Math.cos(a) * Math.cos(e) * 10); l.lookAt(0, 0, 0); scene.add(l); };
rect('#ffffff', 5, -35, 35, 7); rect(lc, 9, 80, 10, 6); rect(lc, 9, -80, 10, 6); rect('#ffffff', 10, 150, 25, 4);

const camera = new THREE.PerspectiveCamera(26, W / H, .1, 100); camera.position.z = c.dist;
const phone = new THREE.Group(); scene.add(phone);
const gltf = await new GLTFLoader().setDRACOLoader(new DRACOLoader().setDecoderPath('/draco/')).loadAsync('/models/iphone.glb');
const model = gltf.scene; model.rotation.y = Math.PI;
const b = new THREE.Box3().setFromObject(model), size = b.getSize(new THREE.Vector3()), ctr = b.getCenter(new THREE.Vector3()), k = 6.3 / size.y;
model.scale.multiplyScalar(k); model.position.copy(ctr.multiplyScalar(-k)); phone.add(model); phone.updateMatrixWorld(true);
const rr = (w, h, r) => { const s = new THREE.Shape(), x = -w / 2, y = -h / 2; s.moveTo(x + r, y); s.lineTo(x + w - r, y); s.absarc(x + w - r, y + r, r, -Math.PI / 2, 0); s.lineTo(x + w, y + h - r); s.absarc(x + w - r, y + h - r, r, 0, Math.PI / 2); s.lineTo(x + r, y + h); s.absarc(x + r, y + h - r, r, Math.PI / 2, Math.PI); s.lineTo(x, y + r); s.absarc(x + r, y + r, r, Math.PI, Math.PI * 1.5); return new THREE.ShapeGeometry(s, 48); };
const uv = (geo, fn) => { const p = geo.attributes.position, u = geo.attributes.uv; for (let i = 0; i < p.count; i++) u.setXY(i, ...fn(p.getX(i), p.getY(i))); return geo; };
let D;
model.traverse(m => {
  if (!m.isMesh) return;
  if (['dxCVrUCvYhjVxqy', 'eShKpuMNVJTRrgg'].includes(m.material.name)) { m.material.color.set('#3a3b3f'); m.material.map = null; m.material.metalness = .9; m.material.roughness = .42; m.material.roughnessMap = null; }
  if (m.material.name === 'pIJKfZsazmcpEiU') {
    const box = new THREE.Box3().setFromObject(m), s = box.getSize(new THREE.Vector3()), o = box.getCenter(new THREE.Vector3());
    D = { w: s.x, h: s.y, x: o.x, y: o.y, z: box.max.z }; m.visible = false;
  }
});
const u = D.w / 402, v = D.h / 874;
const disp = new THREE.Mesh(uv(rr(D.w, D.h, .33), (x, y) => [x / D.w + .5, y / D.h + .5]), new THREE.MeshBasicMaterial({ map: tex, toneMapped: false }));
disp.position.set(D.x, D.y, D.z + .002); phone.add(disp);

function soft(color, w, h, r, blur, alpha) { // blurred rounded rectangle used for shadow and glow
  const S = 120, e = document.createElement('canvas'); e.width = (w + blur * 4) * S; e.height = (h + blur * 4) * S;
  const x = e.getContext('2d'); x.filter = `blur(${blur * S}px)`; x.fillStyle = color; x.beginPath(); x.roundRect(blur * 2 * S, blur * 2 * S, w * S, h * S, r * S); x.fill();
  const t = new THREE.CanvasTexture(e); t.colorSpace = THREE.SRGBColorSpace;
  return new THREE.Mesh(new THREE.PlaneGeometry(w + blur * 4, h + blur * 4), new THREE.MeshBasicMaterial({ map: t, transparent: true, opacity: alpha, depthWrite: false, toneMapped: false }));
}
for (const l of c.lift) {
  const [x, y, w, h] = l.r, gw = w * u, gh = h * v, gr = Math.min(l.rad * u, gh / 2 - .001), cx = D.x + (x + w / 2 - 201) * u, cy = D.y + (437 - y - h / 2) * v;
  const grp = new THREE.Group(); grp.position.set(cx + (l.dx ?? 0), cy + (l.dy ?? 0), D.z + l.z); grp.scale.setScalar(l.s); phone.add(grp);
  const sh = soft('#000', gw, gh, gr, .16, l.soft ?? .85); sh.position.set(0, -.1, -l.z * .5); sh.renderOrder = 1; grp.add(sh);
  const gl = soft(l.glow, gw, gh, gr, .13, c.style ? .4 : .7); gl.position.z = -.03; gl.renderOrder = 2; grp.add(gl);
  const edge = new THREE.Mesh(rr(gw + .022, gh + .022, gr + .011), new THREE.MeshBasicMaterial({ color: new THREE.Color('#fff').lerp(new THREE.Color(l.glow), .5), transparent: true, opacity: c.style ? .9 : .55, toneMapped: false })); edge.position.z = -.004; edge.renderOrder = 3; grp.add(edge);
  const face = new THREE.Mesh(uv(rr(gw, gh, gr), (px, py) => [(x + (px / gw + .5) * w) / 402, 1 - (y + (.5 - py / gh) * h) / 874]), new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, transparent: true })); face.renderOrder = 4; grp.add(face);
}
const rad = Math.PI / 180;
phone.rotation.set(c.pitch * rad, c.yaw * rad, c.roll * rad, 'XYZ'); phone.position.set(c.x, c.y, 0);
renderer.render(scene, camera);
const out = new Image(); out.className = 'phone'; out.src = renderer.domElement.toDataURL(); await out.decode();
root.append(out); window.ready = true;
}
