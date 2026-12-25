// One loop. t = 0 is a settled frame (the poster), and t = T returns to that exact state at rest.
export const T = 13.7;
export const formats = {
  header: { W: 3840, H: 1646, safe: [1097, 493, 1646, 661], font: 130, phone: 2200, cy: 823, R: 2285, L: 1570 },
  search: { W: 3840, H: 2560, safe: [836, 765, 2168, 1030], font: 172, phone: 2900, cy: 1280, R: 2385, L: 1470 },
};
const cl = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), p = (t, a, d) => cl((t - a) / d);
const bez = (x1, y1, x2, y2) => x => { let lo = 0, hi = 1, m; for (let i = 0; i < 30; i++) { m = (lo + hi) / 2; (3 * (1 - m) ** 2 * m * x1 + 3 * (1 - m) * m * m * x2 + m ** 3 < x) ? lo = m : hi = m; } return 3 * (1 - m) ** 2 * m * y1 + 3 * (1 - m) * m * m * y2 + m ** 3; };
const out = bez(.23, 1, .32, 1), io = bez(.77, 0, .175, 1), glide = bez(.5, 0, .1, 1);
const mix = (a, b, k) => a + (b - a) * k;
export const K = { touch: 1.15, tap: 1.55, drop: 1.64, swap: 2.8, slide: 3.1, release: 5.85, pan: 5.95, toast: 6.65, toastEnd: 8.85, spin1: 9.2, spin2: 12.65, spinD: .95 };

export const shots = [{ id: 'log', n: 90 }, { id: 'sl', n: 207 }, { id: 'pr2', n: 255 }, { id: 'map', n: 112 }];
const row = y => [15.5, y, 371, 64];

export function scene(t, F) {
  const s1 = io(p(t, K.spin1, K.spinD)), s2 = io(p(t, K.spin2, K.spinD));
  const pan = glide(p(t, K.pan, .9)), back = s1;
  // The phone turns its back for a moment in each spin; the screen changes while it is hidden.
  const light = t > K.spin1 && s1 > .5 && s2 <= .5;
  const k = F.phone / 874 * .965;
  const yawA = -30, yawB = 30;
  const yaw = t < K.spin2 ? mix(yawA, yawB - 360, s1) : mix(yawB - 360, yawA - 720, s2);
  // Point of the screen (in pt from top) that sits at the vertical centre.
  const focus = t < K.spin1 ? mix(mix(380, 388, io(p(t, K.swap, .8))), 190, pan) : t < K.spin2 ? mix(190, 452, s1) : mix(452, 380, s2);
  const x = t < K.spin2 ? mix(F.R, F.L, s1) : mix(F.L, F.R, s2);
  const pr = t >= K.pan, slK = out(p(t, K.slide + .62, .5)) * (1 - io(p(t, K.release - .3, .3)));
  const toastK = out(p(t, K.toast + .35, .6)) * (1 - out(p(t, K.toastEnd, .35)));
  const press = p(t, K.tap, .1) * (1 - p(t, K.tap + .1, .25));
  const logK = t < K.spin1 ? 1 - out(p(t, K.drop, .45)) : s2 > .999 ? 1 : out(p(t, K.spin2 + .55, T - K.spin2 - .6));
  const mapK = t < K.spin2 ? out(p(t, K.spin1 + .7, .7)) * (1 - out(p(t, K.spin2 - .3, .4))) : 0;
  const fr = (start, at0) => Math.round((t - start) * 60) + at0; // recordings run at 60 fps, aligned to a beat
  const iLog = fr(K.tap + .06, 23), iSl = Math.min(165, fr(K.slide, 0)), iPr = fr(K.release, 0), iMap = fr(K.spin1 + 1.15, 0);
  const screens = light ? [['map', iMap, 1]] : (t >= K.spin2 ? [['log', 0, 1]] : t >= K.release ? [['pr2', iPr, 1]] : [['log', iLog, 1], ['sl', iSl, p(t, K.swap, .3)]]);
  const lifts = {};
  if (light) lifts.map = { r: [20.5, 337, 361, 259], rad: 30, z: .28, s: 1.07, dx: -.14, glow: '#39b54a', hole: '#ededeb', k: mapK };
  else {
    lifts.log = { r: row(348.5), rad: 31, z: .3, s: 1.1, dx: .16, glow: '#5a7bff', hole: '#000', k: logK, press };
    if (t > K.slide && t < K.release) lifts.slide = { r: [26.3, 310.3, 256, 111.7], rad: 28, z: .3, s: 1.14, dx: .1, glow: '#ff7a33', hole: '#101012', k: slK };
    if (pr && t < K.spin1 + .5) lifts.toast = { r: [16.5, 69, 369, 66], rad: 33, z: .3, s: 1.1, dx: .16, glow: '#ffbf1f', hole: '#000', k: toastK };
  }
  const ta = p(t, K.touch, .25) * (1 - p(t, K.tap + .12, .2));
  const sx = p(t, K.slide + 1.2, .95), sa = p(t, K.slide + .1, .25) * (1 - p(t, K.release - .05, .2));
  const touch = sa > 0 ? { x: mix(152, 211, sx), y: 458, r: 22, a: sa * .75 } : { x: 313, y: 380, r: mix(26, 21, press), a: ta };
  const dim = p(t, K.slide + .33, .3) * (1 - p(t, K.release + .1, .2));
  return { screens, dim, lifts, touch, phone: { x, y: F.cy - (437 - focus) * k * .98 * -1, h: F.phone, yaw, pitch: -8 }, spin: s1 - s2 };
}

// Words blur in with a stagger and blur out together.
const word = (tin, tout, wrap) => (t, n) => {
  if (wrap) { const a = out(p(t, tin + n * .08, .45)); if (t > T / 2) return [a, 18 * (1 - a), mix(.94, 1, a)]; }
  const i = wrap ? 1 : out(p(t, tin + n * .08, .45)), o = p(t, tout + n * .03, .2);
  return [i * (1 - o), 18 * (1 - i) + 16 * o, mix(.94, 1, i)];
};
const left = F => F.safe[0] + 8, right = F => F.H < 2000 ? 2112 : 2140;
export const titles = [
  { html: 'Log a |set\nin |#ff5a1fone tap', side: left, word: word(K.spin2 + .42, K.swap, true) },
  { html: 'Slide to\n#7b4dffadjust', side: left, word: word(K.swap + .3, K.pan - .05) },
  { html: 'Beat |your\n#ffab00PR', side: left, word: word(K.toast - .05, K.spin1) },
  { html: 'See every\n|#22b83amuscle\nyou |hit', side: right, word: word(K.spin1 + .55, K.spin2) },
];

const tau = Math.PI * 2, wide = F => F.H < 2000;
const flat = (shot, w, hx, hy, sx, sy, amp, ph) => ({ shot, w, at: (t, F, s) => [(wide(F) ? hx : sx) - s.spin * 46, F.H / 2 - w * 1.087 + (wide(F) ? hy : sy) + Math.sin(tau * t / T + ph) * amp] });
export const flats = [
  flat('light/library', 560, -240, -150, 190, -690, 55, 0), flat('light/streak', 560, 400, 190, 190, 590, 55, .5),
  flat('light/badges', 560, 2885, 150, 3090, 690, 55, 3.1), flat('light/plan', 560, 3525, -190, 3090, -590, 55, 3.6),
];
