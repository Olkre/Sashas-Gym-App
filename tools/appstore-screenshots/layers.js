import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { DRACOLoader } from 'three/examples/jsm/loaders/DRACOLoader.js';
import { RectAreaLightUniformsLib } from 'three/examples/jsm/lights/RectAreaLightUniformsLib.js';
let W = 1320, H = 2868; const SS = 2, PT = 3, rad = Math.PI / 180;
let renderer, pmrem;
const el = (cls, html) => { const e = document.createElement('div'); e.className = cls; if (html) e.innerHTML = html; return e; };

export async function layers(c, root) {
  if (c.size) { [W, H] = c.size; Object.assign(root.style, { width: W + 'px', height: H + 'px' }); }
  root.className = 'pop'; root.style.setProperty('--ink', c.ink); root.style.setProperty('--hi', c.hi ?? c.ink);
  if (c.wash) root.append(Object.assign(el('wash'), { style: `background:${c.wash}` }));
  renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setPixelRatio(1); renderer.setSize(W * SS, H * SS, false); renderer.setClearColor(0, 0);
  pmrem = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), .04).texture; RectAreaLightUniformsLib.init();
  for (const i of c.items) {
    if (i.t === 'text') {
      const e = el('ttl', i.h); Object.assign(e.style, { left: i.x + 'px', top: i.y + 'px', fontSize: i.size + 'px', ...(i.css ?? {}) }); tilt(e, i); root.append(e); continue;
    }
    if (i.t === 'html') { const e = el(i.cls ?? '', i.h); Object.assign(e.style, { position: 'absolute', ...i.css }); tilt(e, i); root.append(e); continue; }
    if (i.t === 'icons') { await iconWord(i, root); continue; }
    const scene = new THREE.Scene(); scene.environment = pmrem;
    const k = i.t === 'phone' ? i.h / 6.3 : i.s; // px per unit
    const cam = new THREE.OrthographicCamera(-i.x / k, (W - i.x) / k, i.y / k, (i.y - H) / k, .1, 100); cam.position.z = 40;
    let view = cam;
    if (i.persp) { // near camera: px per unit stays k at the phone's center
      view = new THREE.PerspectiveCamera(2 * Math.atan(H / k / 2 / i.persp) / rad, W / H, .1, 100); view.position.z = i.persp; view.setViewOffset(W, H, W / 2 - i.x, H / 2 - i.y, W, H);
    }
    if (i.t === 'phone') await phone(scene, i, c); else object(scene, i);
    renderer.render(scene, view);
    const out = new Image(); out.className = 'phone'; out.src = renderer.domElement.toDataURL(); await out.decode();
    const s = i.shadow ?? (i.t === 'phone' ? [-70, 60, 70, .34] : [-24, 44, 40, .3]);
    out.style.filter = (i.blur ? `blur(${i.blur}px) ` : '') + `drop-shadow(${s[0]}px ${s[1]}px ${s[2]}px rgba(0,0,0,${s[3]}))`;
    if (i.mask) out.style.webkitMask = i.mask;
    root.append(out);
  }
  window.ready = true;
}
// Leans a headline back like the phone below it. Items sharing a tilt share its pivot, so they stay on one plane.
const tilt = (e, i) => { if (!i.tilt) return; const [py, deg, d, sx, sy] = i.tilt; Object.assign(e.style, { transformOrigin: `${660 - i.x}px ${py - i.y}px`, transform: `perspective(${d}px) rotateX(${deg}deg) scale(${sx}, ${sy})` }); };
const rect = (scene, color, power, az, ele, size) => { const l = new THREE.RectAreaLight(color, power, size, size), a = az * rad, e = ele * rad; l.position.set(Math.sin(a) * Math.cos(e) * 10, Math.sin(e) * 10, Math.cos(a) * Math.cos(e) * 10); l.lookAt(0, 0, 0); scene.add(l); };

const rrShape = (w, h, r) => { const s = new THREE.Shape(), x = -w / 2, y = -h / 2; s.moveTo(x + r, y); s.lineTo(x + w - r, y); s.absarc(x + w - r, y + r, r, -Math.PI / 2, 0); s.lineTo(x + w, y + h - r); s.absarc(x + w - r, y + h - r, r, 0, Math.PI / 2); s.lineTo(x + r, y + h); s.absarc(x + r, y + h - r, r, Math.PI / 2, Math.PI); s.lineTo(x, y + r); s.absarc(x + r, y + r, r, Math.PI, Math.PI * 1.5); return s; };
const rr = (w, h, r) => new THREE.ShapeGeometry(rrShape(w, h, r), 48);
const uvs = (geo, fn) => { const p = geo.attributes.position, u = geo.attributes.uv; for (let i = 0; i < p.count; i++) u.setXY(i, ...fn(p.getX(i), p.getY(i))); return geo; };
function soft(color, w, h, r, blur, alpha) {
  const S = 120, e = document.createElement('canvas'); e.width = (w + blur * 4) * S; e.height = (h + blur * 4) * S;
  const x = e.getContext('2d'); x.filter = `blur(${blur * S}px)`; x.fillStyle = color; x.beginPath(); x.roundRect(blur * 2 * S, blur * 2 * S, w * S, h * S, r * S); x.fill();
  const t = new THREE.CanvasTexture(e); t.colorSpace = THREE.SRGBColorSpace;
  return new THREE.Mesh(new THREE.PlaneGeometry(w + blur * 4, h + blur * 4), new THREE.MeshBasicMaterial({ map: t, transparent: true, opacity: alpha, depthWrite: false, toneMapped: false }));
}
// Corner smoothing as in Figma / corne.rs. Returns the outline as points, always the same count,
// so outlines of different sizes can be joined. All phone outlines share one corner center.
function squircle(w, h, r, s = .6) {
  const m = Math.min(w, h) / 2; r = Math.min(r, m); s = Math.max(0, Math.min(s, m / r - 1));
  const p = (1 + s) * r, arc = 90 * (1 - s), al = Math.sin(arc / 2 * rad) * r * Math.SQRT2, t = r * Math.tan((90 - arc) / 4 * rad), c = t * Math.cos(45 * s * rad), d = c * Math.tan(45 * s * rad), B = (p - al - c - d) / 3, A = 2 * B;
  const bez = (P, n, o) => { for (let i = 0; i < n; i++) { const t = i / n, u = 1 - t; o.push([0, 1].map(k => u ** 3 * P[0][k] + 3 * u * u * t * P[1][k] + 3 * u * t * t * P[2][k] + t ** 3 * P[3][k])); } };
  // one corner, moving right then down, from (-p, 0) to (0, p) with the sharp corner at (0, 0)
  const C = []; bez([[-p, 0], [-p + A, 0], [-p + A + B, 0], [-p + A + B + c, d]], 20, C);
  const a0 = Math.atan2(d - r, -p + A + B + c + r), a1 = -Math.PI / 2 - a0; // arc about (-r, r)
  for (let i = 0; i < 24; i++) { const q = a0 + (a1 - a0) * i / 24; C.push([-r + Math.cos(q) * r, r + Math.sin(q) * r]); }
  bez([[-d, p - A - B - c], [0, p - A - B], [0, p - A], [0, p]], 20, C); C.push([0, p]);
  const out = [], turn = (q, n) => { let [x, y] = q; while (n--) [x, y] = [-y, x]; return [x, y]; };
  [[w / 2, -h / 2], [w / 2, h / 2], [-w / 2, h / 2], [-w / 2, -h / 2]].forEach((o, i) => C.forEach(q => { const [x, y] = turn(q, i); out.push([o[0] + x, -(o[1] + y)]); }));
  return out; // y up, clockwise from the top edge
}
const sqShape = (w, h, r) => new THREE.Shape(squircle(w, h, r).reverse().map(p => new THREE.Vector2(...p)));
const sq = (w, h, r) => new THREE.ShapeGeometry(sqShape(w, h, r));
const sqPath = (g, x, y, w, h, r) => { g.beginPath(); squircle(w, h, r).forEach(([a, b], i) => g[i ? 'lineTo' : 'moveTo'](x + w / 2 + a, y + h / 2 - b)); g.closePath(); };
const PTU = 6.3 / 904; // screen size comes from the capture; // phone is 904 pt tall: 874 screen + 2 x (9 glass + 6 metal)
const R = 62; // screen corner in points; 71 for the glass and 77 for the metal keep every border even
function body(grp, frame, rim, yaw) {
  const u = PTU, even = rim === 'even', mat = even ? new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false }) : new THREE.MeshPhysicalMaterial({ color: frame, metalness: .85, roughness: .38, ...(rim ?? {}) });
  const prof = [], T = 26, bv = 7; // half depth and edge rounding, points
  for (let i = 0; i <= 10; i++) { const q = i / 10 * Math.PI / 2; prof.push([bv - Math.sin(q) * bv, T - bv + Math.cos(q) * bv]); }
  for (let i = 10; i >= 0; i--) { const q = i / 10 * Math.PI / 2; prof.push([bv - Math.sin(q) * bv, -(T - bv + Math.cos(q) * bv)]); }
  const pos = [], idx = [], n = squircle(432, 904, 77).length;
  for (const [ins, z] of prof) for (const [x, y] of squircle(432 - ins * 2, 904 - ins * 2, 77 - ins)) pos.push(x * u, y * u, z * u);
  for (let j = 0; j < prof.length - 1; j++) for (let i = 0; i < n; i++) { const k = (i + 1) % n, a = j * n + i, b = j * n + k, c = a + n, d = b + n; idx.push(a, b, c, b, d, c); }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setIndex(idx); g.computeVertexNormals(); mat.side = 2; grp.add(new THREE.Mesh(g, mat));
  if (even) { // the same soft metal edge all the way around, for a front-on phone on black
    const col = [], P = g.attributes.position; for (let v = 0; v < P.count; v++) { const q = Math.min(1, v / n / 10 | 0 ? 1 : (v / n | 0) / 10), b = .05 + .3 * Math.exp(-(((q - .62) / .26) ** 2)); col.push(b, b, b * 1.06); }
    g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
  }
  const key = even ? new THREE.MeshBasicMaterial({ color: '#2c2c30', toneMapped: false }) : mat;
  for (const [x, y, h] of [[-216, 240, 34], [-216, 168, 62], [-216, 92, 62], [216, 140, 104], [216, -120, 78]]) { // buttons: a pill seen from the side, 2.5 pt proud
    const e = new THREE.Mesh(new THREE.ExtrudeGeometry(rrShape(14 * u, h * u, 6.9 * u), { depth: 1.4 * u, bevelEnabled: true, bevelSize: 1.2 * u, bevelOffset: -1.2 * u, bevelThickness: 1.2 * u, bevelSegments: 6, curveSegments: 24 }), key);
    e.rotation.y = Math.sign(x) * Math.PI / 2; e.position.set(Math.sign(x) * 215.9 * u, y * u, 0); grp.add(e); }
  if (yaw) { const band = new THREE.MeshStandardMaterial({ color: '#4a4c52', roughness: .7, metalness: .3 });
    for (const sx of [-1, 1]) for (const sy of [-1, 1]) { const e = new THREE.Mesh(new THREE.PlaneGeometry(38 * u, 4 * u), band); e.rotation.y = sx * Math.PI / 2; e.position.set(sx * 216.1 * u, sy * 345 * u, 0); grp.add(e); } }
  const glass = new THREE.Mesh(sq(420 * u, 892 * u, 71 * u), new THREE.MeshBasicMaterial({ color: '#030304', toneMapped: false })); glass.position.z = (T + .05) * u; grp.add(glass);
  return (T + .4) * u;
}
// Highlight styles for lifted controls: 'lift' (tilted card over a dashed slot), 'edge' (wide strip with a solid border),
// 'focus' (the rest goes quiet), 'pen' (hand-drawn loop), 'clean' (raised, plain shadow).
const HL = new URLSearchParams(location.search).get('hl');
async function phone(scene, c, card) {
  const style = HL ?? c.hl ?? 'clean', ink = card.hi ?? '#ff5a1f', lifts = c.lift;
  const img = new Image(); img.src = `/captures/${c.shot}.png`; await img.decode();
  const cv = document.createElement('canvas'); cv.width = img.width; cv.height = img.height;
  const g = cv.getContext('2d'); g.drawImage(img, 0, 0);
  for (const [x, y, w, h, col] of c.erase ?? []) { g.fillStyle = col ?? '#0c0d0f'; g.fillRect(x * PT, y * PT, w * PT, h * PT); }
  if (!c.bare) {
    g.fillStyle = '#000'; g.beginPath(); g.roundRect(138.5 * PT, 14 * PT, 125 * PT, 37 * PT, 18.5 * PT); g.fill();
    const ln = g.createRadialGradient(243 * PT, 31.5 * PT, 2, 244 * PT, 32.5 * PT, 7 * PT);
    ln.addColorStop(0, '#2b3a66'); ln.addColorStop(.35, '#131a30'); ln.addColorStop(.8, '#07090f'); ln.addColorStop(1, '#000');
    g.fillStyle = ln; g.beginPath(); g.arc(244 * PT, 32.5 * PT, 6.2 * PT, 0, 7); g.fill();
  }
  const sw = img.width / PT, scrH = img.height / PT, SW = sw * PTU, SH = scrH * PTU;
  const base = document.createElement('canvas'); base.width = cv.width; base.height = cv.height; const bg = base.getContext('2d'); bg.drawImage(cv, 0, 0);
  if (style === 'focus' && lifts.length) {
    bg.filter = 'blur(5px)'; bg.drawImage(cv, 0, 0); bg.filter = 'none';
    bg.fillStyle = c.shot.startsWith('dark') ? 'rgba(0,0,0,.62)' : 'rgba(250,250,250,.72)'; bg.fillRect(0, 0, base.width, base.height);
    if (!c.bare) bg.drawImage(cv, 0, 0, cv.width, 56 * PT, 0, 0, cv.width, 56 * PT);
    for (const l of lifts) { const [x, y, w, h] = l.r; bg.save(); sqPath(bg, x * PT, y * PT, w * PT, h * PT, l.rad * PT); bg.clip(); bg.drawImage(cv, 0, 0); bg.restore(); }
  } else if (style !== 'pen') for (const l of lifts) if (l.hole) {
    const [x, y, w, h] = l.r; bg.fillStyle = l.hole; sqPath(bg, (x - 2) * PT, (y - 2) * PT, (w + 4) * PT, (h + 4) * PT, l.rad * PT); bg.fill();
    if (style === 'lift') { bg.setLineDash([15, 15]); bg.lineCap = 'round'; bg.lineWidth = 5; bg.strokeStyle = ink; sqPath(bg, (x + 1) * PT, (y + 1) * PT, (w - 2) * PT, (h - 2) * PT, l.rad * PT); bg.stroke(); bg.setLineDash([]); }
  }
  const tx = k => { const t = new THREE.CanvasTexture(k); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = renderer.capabilities.getMaxAnisotropy(); return t; };
  const btex = tx(base), tex = tx(cv), basic = (map, o = {}) => new THREE.MeshBasicMaterial({ map, toneMapped: false, ...o });
  scene.environmentIntensity = c.env ?? .5; scene.add(new THREE.HemisphereLight('#ffffff', '#8d8f99', c.hemi ?? 1.6));
  if (c.rimLit) for (const x of [-1, 1]) rect(scene, '#ffffff', c.rimLit, x * 118, 0, 7);
  else if (!c.yaw) { rect(scene, '#ffffff', 2.5, 0, 75, 8); for (const x of [-1, 1]) rect(scene, '#ffffff', 2, x * 80, 0, 6); }
  else { const x = c.yaw < 0 ? 1 : -1; rect(scene, '#e9f0ff', 3, x * 113, 10, 6); rect(scene, '#ffffff', 4, x * 70, 20, 5); rect(scene, '#ffffff', 2, -20 * x, 60, 6); }
  const grp = new THREE.Group(); scene.add(grp);
  const z0 = c.bare ? 0 : body(grp, c.frame ?? '#3a3b3f', c.rim, c.yaw), u = PTU;
  grp.add(Object.assign(new THREE.Mesh(uvs(sq(SW, SH, (c.bareR ?? R) * u), (x, y) => [x / SW + .5, y / SH + .5]), basic(btex)), {})); grp.children.at(-1).position.z = z0;
  if (c.bare) { const e = 1.3, b = new THREE.Mesh(sq(SW + e * 2 * u, SH + e * 2 * u, ((c.bareR ?? R) + e) * u), new THREE.MeshBasicMaterial({ color: '#cfcfcd', toneMapped: false })); b.position.z = z0 - .01; grp.add(b); }
  for (const l of lifts) {
    const src = l.shot ? await (async () => { const m = new Image(); m.src = `/captures/${l.shot}.png`; await m.decode(); const k = document.createElement('canvas'); k.width = m.width; k.height = m.height; k.getContext('2d').drawImage(m, 0, 0); return tx(k); })() : tex; // a card from another screen
    const [x, y, w, h] = l.r, gw = w * u, gh = h * u, gr = l.rad * u, cx = (x + w / 2 - sw / 2) * u, cy = (scrH / 2 - y - h / 2) * u;
    if (style === 'focus') continue;
    if (style === 'pen') {
      const e = document.createElement('canvas'), K = 3, pad = 34; e.width = (w + pad * 2) * K; e.height = (h + pad * 2) * K; const q = e.getContext('2d'); q.strokeStyle = ink; q.lineWidth = 7 * K; q.lineCap = q.lineJoin = 'round'; q.beginPath();
      const M = 260; for (let i = 0; i <= M; i++) { const t = -2.5 + i / M * (Math.PI * 2 * 1.16), k = i / M, wob = 1 + .018 * Math.sin(t * 2.3 + 1) - .035 * (k - .5), P = v => Math.sign(v) * Math.abs(v) ** (w / h > 2.5 ? .55 : .62);
        q.lineTo(e.width / 2 + P(Math.cos(t)) * (w / 2 + 15) * K * wob, e.height / 2 + P(Math.sin(t)) * (h / 2 + 15 + 7 * k) * K * wob); } q.stroke();
      const m = new THREE.Mesh(new THREE.PlaneGeometry((w + pad * 2) * u, (h + pad * 2) * u), basic(tx(e), { transparent: true, depthTest: false })); m.position.set(cx, cy, z0 + .01); m.renderOrder = 9; grp.add(m); continue;
    }
    const k = style === 'edge' ? (l.se ?? l.s * 1.06) : l.s, lz = style === 'edge' ? .05 : l.z * (style === 'lift' ? .8 : .6);
    const p = new THREE.Group(); p.position.set(cx + (l.dx ?? 0) * (style === 'edge' ? .25 : .7), cy + (l.dy ?? 0), z0 + lz); p.scale.setScalar(k); if (style === 'lift') { p.rotation.z = (l.rot ?? -3.5) * rad; p.position.y += Math.min(.3, gh * .38); p.position.x += .1; } grp.add(p);
    const sh = soft('#000', gw * .96, gh * .9, gr, style === 'edge' ? .06 : .13, l.soft ? .3 : .55); sh.position.set(0, style === 'edge' ? -.05 : -.12, -.02); sh.renderOrder = 1; p.add(sh);
    const bw = style === 'edge' ? .05 : .012, ec = style === 'edge' ? ink : c.shot.startsWith('dark') ? '#4a4b50' : '#ffffff';
    const edge = new THREE.Mesh(sq(gw + bw * 2, gh + bw * 2, gr + bw), new THREE.MeshBasicMaterial({ color: ec, toneMapped: false })); edge.position.z = -.004; edge.renderOrder = 3; p.add(edge);
    const face = new THREE.Mesh(uvs(sq(gw, gh, gr), (px, py) => [(x + (px / gw + .5) * w) / sw, 1 - (y + (.5 - py / gh) * h) / scrH]), basic(src, { transparent: true })); face.renderOrder = 4; p.add(face);
  }
  grp.rotation.set(c.pitch * rad, c.yaw * rad, c.roll * rad, 'XYZ');
}

// Shiny objects, about 2 units across before `s` px per unit.
const gloss = (c, o = {}) => new THREE.MeshPhysicalMaterial({ color: c, roughness: .28, metalness: 0, clearcoat: 1, clearcoatRoughness: .12, ...o });
const steel = () => new THREE.MeshPhysicalMaterial({ color: '#d4d7dc', metalness: 1, roughness: .22 });
const puffy = (shape, d = .32, b = .2) => { const g = new THREE.ExtrudeGeometry(shape, { depth: d, bevelEnabled: true, bevelThickness: b, bevelSize: b, bevelOffset: -b * .35, bevelSegments: 18, curveSegments: 40 }); g.center(); return g; };
const poly = pts => { const s = new THREE.Shape(); pts.forEach(([x, y], i) => i ? s.lineTo(x, y) : s.moveTo(x, y)); s.closePath(); return s; };
// Rounds the corners of a polygon.
const round = (pts, r) => { const s = new THREE.Shape(), n = pts.length; pts.forEach((p, i) => { const a = pts[(i + n - 1) % n], b = pts[(i + 1) % n]; const t = (q) => { const dx = q[0] - p[0], dy = q[1] - p[1], l = Math.hypot(dx, dy), k = Math.min(r, l * .45) / l; return [p[0] + dx * k, p[1] + dy * k]; }; const A = t(a), B = t(b); i ? s.lineTo(...A) : s.moveTo(...A); s.quadraticCurveTo(p[0], p[1], ...B); }); s.closePath(); return s; };
const lathe = (pts, seg = 128) => new THREE.LatheGeometry(new THREE.SplineCurve(pts.map(p => new THREE.Vector2(...p))).getPoints(160), seg);
function object(scene, i) {
  scene.environmentIntensity = .75; scene.add(new THREE.HemisphereLight('#ffffff', i.c, 1.1));
  rect(scene, '#ffffff', 7, -40, 45, 7); rect(scene, '#ffffff', 5, 120, 20, 5);
  const g = new THREE.Group(); scene.add(g); const add = (geo, mat, f) => { const m = new THREE.Mesh(geo, mat); f?.(m); g.add(m); return m; };
  const K = {
    plate() {
      const pr = [[.16, .16], [.36, .16], [.4, .12], [.42, .08], [.76, .08], [.8, .12], [.83, .17], [.96, .17], [1, .13], [1, -.13], [.96, -.17], [.83, -.17], [.8, -.12], [.76, -.08], [.42, -.08], [.4, -.12], [.36, -.16], [.16, -.16], [.16, .16]];
      add(new THREE.LatheGeometry(pr.map(p => new THREE.Vector2(...p)), 160), gloss(i.c, { roughness: .42, clearcoat: .6, side: 2 }), m => m.rotation.x = Math.PI / 2);
      add(new THREE.TorusGeometry(.26, .06, 24, 96), steel(), m => m.position.z = .15);
      if (i.label) { const S = 1024, e = document.createElement('canvas'); e.width = e.height = S; const x = e.getContext('2d'); x.fillStyle = i.lc ?? '#fff'; x.textAlign = 'center'; x.textBaseline = 'middle'; x.font = '900 120px "SF Pro Rounded"';
        for (const a of [0, Math.PI]) { x.save(); x.translate(S / 2, S / 2); x.rotate(a); x.fillText(i.label + ' LB', 0, -S * .3); x.restore(); }
        const t = new THREE.CanvasTexture(e); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 16; add(new THREE.PlaneGeometry(2, 2), new THREE.MeshStandardMaterial({ map: t, transparent: true, roughness: .5 }), m => m.position.z = .086); }
    },
    check() { add(puffy(round([[-.95, 0], [-.6, .36], [-.25, .02], [.65, .85], [1, .5], [-.25, -.7]], .16), .25, .18), gloss(i.c)); },
    bolt() { add(puffy(round([[.2, 1.1], [-.75, -.15], [-.08, -.15], [-.25, -1.1], [.75, .2], [.08, .2]], .16), .28, .2), gloss(i.c)); },
    star() { const p = []; for (let a = 0; a < 8; a++) { const r = a % 2 ? .38 : 1.1, t = a * Math.PI / 4; p.push([Math.sin(t) * r, Math.cos(t) * r]); } add(puffy(round(p, .3), .22, .22), gloss(i.c)); },
    flame() { const F = k => { const s = new THREE.Shape(), q = (...a) => s.bezierCurveTo(...a.map(v => v * k)); s.moveTo(.12 * k, 1.1 * k); q(.3, .55, .82, .25, .78, -.35); q(.75, -.85, .35, -1.05, 0, -1.05); q(-.45, -1.05, -.8, -.75, -.78, -.25); q(-.76, .1, -.5, .25, -.42, .5); q(-.2, .42, -.16, .3, -.1, .22); q(.08, .45, .1, .8, .12, 1.1); return s; };
      add(puffy(F(1), .3, .14), gloss(i.c)); add(puffy(F(.5), .2, .1), gloss('#ffd84a'), m => { m.position.set(.02, -.38, .28); }); },
    trophy() { const gold = () => new THREE.MeshPhysicalMaterial({ color: i.c, metalness: .75, roughness: .2, clearcoat: 1, side: 2 });
      add(lathe([[0, -.1], [.2, -.08], [.5, .15], [.64, .55], [.68, 1], [.72, 1.04], [.66, 1.06], [.6, 1], [.5, .6], [0, .3]]), gold());
      add(lathe([[.0, -.6], [.14, -.58], [.1, -.4], [.12, -.2], [.2, -.06]]), gold()); add(lathe([[0, -.78], [.45, -.78], [.46, -.7], [.3, -.6], [0, -.56]]), gold());
      add(new THREE.CylinderGeometry(.5, .56, .3, 96), gloss('#1b1b1f'), m => m.position.y = -.93);
      for (const d of [-1, 1]) add(new THREE.TorusGeometry(.3, .075, 24, 64), gold(), m => { m.position.set(d * .68, .62, 0); m.scale.set(.85, 1.05, 1); });
      const p = []; for (let a = 0; a < 10; a++) { const r = a % 2 ? .13 : .27, t = a * Math.PI / 5; p.push([Math.sin(t) * r, Math.cos(t) * r]); } add(puffy(round(p, .05), .06, .05), gloss('#fff6d8'), m => { m.position.set(0, .6, .62); m.rotation.x = -.15; }); },
    dumbbell() { add(new THREE.CapsuleGeometry(.14, 1.5, 12, 48), steel(), m => m.rotation.z = Math.PI / 2);
      for (const d of [-1, 1]) for (const [x, r, w] of [[.62, .62, .26], [.93, .5, .22], [1.16, .36, .16]]) add(new THREE.LatheGeometry([[0, w / 2], [r - .07, w / 2], [r - .02, w / 2 - .02], [r, w / 2 - .07], [r, -w / 2 + .07], [r - .02, -w / 2 + .02], [r - .07, -w / 2], [0, -w / 2]].map(p => new THREE.Vector2(...p)), 96), gloss(r > .55 ? i.c : r > .4 ? '#222327' : i.c, { side: 2 }), m => { m.rotation.z = Math.PI / 2; m.position.x = d * x; }); },
    kettle() { add(new THREE.SphereGeometry(.8, 96, 64), gloss(i.c, { roughness: .38 }), m => { m.position.y = -.3; m.scale.y = .95; });
      const cv = new THREE.CatmullRomCurve3([[-.45, .2, 0], [-.62, .62, 0], [-.45, 1.02, 0], [0, 1.12, 0], [.45, 1.02, 0], [.62, .62, 0], [.45, .2, 0]].map(p => new THREE.Vector3(...p))); add(new THREE.TubeGeometry(cv, 120, .145, 32), gloss(i.c, { roughness: .38 }));
      add(new THREE.TorusGeometry(.5, .012, 8, 64), gloss('#fff'), m => m.visible = false); },
  };
  K[i.kind](); g.rotation.set(i.rx, i.ry, i.rz);
}

// "100+" drawn with the app's own exercise icons, one per spot along each stroke.
const names = 'benchpress gen14 pullupbar gen4 latpulldown gen2 gen17 legpress gen8 kettlebell gen1 hammercurl gen9 barbellrow gen13 cablerow gen10 squat gen3 lateraldumbbellraise gen16 legextension gen7 overheadpress gen6 facepull gen15 inclinedumbbellpress gen5 deadlift bouldering gen11 legcurl gen12 singlearmdumbbellpreachercurl pecdeck tricepoverheadextension hipabductionadduction dipstation seatedoverheadshoulderpress glutelift smithmachine calfextensionmachine absmachine forearmbarbellcurl kneelingsinglecablelatpulldown singlearmmtsrow weightedhangs cablelateralraise stretch machine bodyweight cable barbell bench'.split(' ');
const hues = ['#0a960a', '#128c96', '#7852c4', '#d97029', '#3375d9', '#cc4275'];
async function iconWord(i, root) {
  const Q = 1, w = W / Q, h = i.h / Q, mk = document.createElement('canvas'); mk.width = w; mk.height = h; const m = mk.getContext('2d'); m.scale(1 / Q, 1 / Q);
  await document.fonts.ready; m.textBaseline = 'alphabetic';
  for (const [t, x, y, size, sp] of i.words) { m.font = `700 ${size}px "SF Pro Rounded"`; m.letterSpacing = (sp ?? 0) + 'px'; m.fillText(t, x, y); }
  const free = new Uint8Array(w * h); m.getImageData(0, 0, w, h).data.forEach((v, k) => k % 4 === 3 && (free[k >> 2] = v > 128));
  const icons = []; // trimmed to their own outline
  for (const n of names) {
    const img = new Image(), x = n.startsWith('gen') ? 'png' : 'svg'; img.src = `/captures/icons/${n}.${x}`; await img.decode();
    const Z = 400, cv = document.createElement('canvas'); cv.width = cv.height = Z; const g = cv.getContext('2d', { willReadFrequently: true }); g.drawImage(img, 0, 0, Z, Z);
    const d = g.getImageData(0, 0, Z, Z).data; let a = Z, b = Z, c = 0, e = 0;
    for (let q = 0; q < Z * Z; q++) if (d[q * 4 + 3] > 40) { const X = q % Z, Y = q / Z | 0; a = Math.min(a, X); c = Math.max(c, X); b = Math.min(b, Y); e = Math.max(e, Y); }
    const M = Math.max(c - a, e - b) + 1, o = document.createElement('canvas'), bw = c - a + 1, bh = e - b + 1, k = 300 / M; o.width = bw * k; o.height = bh * k;
    o.getContext('2d').drawImage(cv, a, b, bw, bh, 0, 0, o.width, o.height); const tint = (i.colors ?? [i.color ?? '#0b0b0c']).map(col => { const t = document.createElement('canvas'); t.width = o.width; t.height = o.height; const x = t.getContext('2d'); x.drawImage(o, 0, 0); x.globalCompositeOperation = 'source-in'; x.fillStyle = col; x.fillRect(0, 0, t.width, t.height); return t; });
    icons.push({ o, tint, rw: bw / M, rh: bh / M });
  }
  let seed = 7; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const out = document.createElement('canvas'); out.width = W * 2; out.height = i.h * 2; const O = out.getContext('2d'); O.imageSmoothingQuality = 'high';
  let count = 0; const spots = []; for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) if (free[y * w + x]) spots.push(y * w + x);
  const shuffle = a => { for (let k = a.length - 1; k > 0; k--) { const j = rnd() * (k + 1) | 0; [a[k], a[j]] = [a[j], a[k]]; } };
  const order = icons.map((_, k) => k);
  for (const S of i.sizes) { // pack by the real silhouette, so figures tuck into each other
    const g = Math.round(i.gap / Q), kit = icons.map(ic => { const bw = Math.max(2, Math.round(ic.rw * S / Q)), bh = Math.max(2, Math.round(ic.rh * S / Q)), e = document.createElement('canvas'); e.width = bw; e.height = bh; const x = e.getContext('2d'); x.drawImage(ic.o, 0, 0, bw, bh);
      const d = x.getImageData(0, 0, bw, bh).data, ink = []; for (let k = 0; k < bw * bh; k++) if (d[k * 4 + 3] > 70) ink.push([k % bw - (bw >> 1), (k / bw | 0) - (bh >> 1)]);
      return { ic, bw, bh, ink, fill: ink.length / bw / bh }; });
    shuffle(spots);
    for (const p of spots) {
      if (!free[p]) continue; const x = p % w, y = p / w | 0; shuffle(order);
      for (const id of order.slice(0, 5)) {
        const t = kit[id]; if (S < 30 && t.fill < .3) continue;
        if (!t.ink.every(([a, b]) => { const X = x + a, Y = y + b; return X >= 0 && Y >= 0 && X < w && Y < h && free[Y * w + X]; })) continue;
        for (const [a, b] of t.ink) for (let v = -g; v <= g; v++) for (let u = -g; u <= g; u++) { const X = x + a + u, Y = y + b + v; if (X >= 0 && Y >= 0 && X < w && Y < h) free[Y * w + X] = 0; }
        O.drawImage(t.ic.tint[rnd() * t.ic.tint.length | 0], (x - (t.bw >> 1)) * Q * 2, (y - (t.bh >> 1)) * Q * 2, t.bw * Q * 2, t.bh * Q * 2); count++; break;
      }
    }
  }
  if (i.plus) { // too small to pack: nine icons in a cross
    const [px, py, step, size] = i.plus, full = icons.filter(k => k.rw > .8 && k.rh > .7);
    [[0, 0], [0, -2], [0, -1], [0, 1], [0, 2], [-2, 0], [-1, 0], [1, 0], [2, 0]].forEach(([a, b], n) => { const k = full[n % full.length], bw = k.rw * size, bh = k.rh * size; O.drawImage(k.tint[(n * 3 + 1) % k.tint.length], (px + a * step - bw / 2) * 2, (py + b * step - bh / 2) * 2, bw * 2, bh * 2); count++; });
  }
  const im = new Image(); im.src = out.toDataURL(); await im.decode(); Object.assign(im.style, { position: 'absolute', left: i.x + 'px', top: i.y + 'px', width: W + 'px', height: i.h + 'px' }); tilt(im, i); root.append(im);
  root.dataset.icons = count;
}
