// Layered cards: text, phones and 3D objects, each with its own depth, blur and shadow.
// Coordinates are card pixels; an object placed past 0 or 1320 continues on the next card.
// Angle comes from the saved Mockup Studio preset "x init top half" (pitch -10.92, yaw -35.65, very long lens).
const A = { yaw: -35.65, pitch: -10.92, roll: 0 }, M = { yaw: 35.65, pitch: -10.92, roll: 0 };
const row = y => [15.5, y, 371, 64];
const D = 'dark/', L = 'light/';
const T = (h, x, y, size, o = {}) => ({ t: 'text', h, x, y, size, ...o });
const P = (shot, x, y, h, o = {}) => ({ t: 'phone', shot, x, y, h, lift: [], ...A, ...o });
const O = (kind, x, y, s, o = {}) => ({ t: 'obj', kind, x, y, s, rx: 0, ry: 0, rz: 0, ...o });
const H = (h, css) => ({ t: 'html', h, css });
const card = (id, bg, items, o = {}) => ({ id, pop: true, bg, items, light: ['#ffffff', 0, 0], ink: '#fff', ...o });
// Lifted controls, cut out of the screen below so there is never a second copy.
const up = {
  log: () => [{ r: row(348.5), rad: 31, z: .3, s: 1.12, dx: .18, glow: '#5a7bff', hole: '#000' }],
  logL: () => [{ r: row(348.5), rad: 31, z: .3, s: 1.12, dx: .18, glow: '#5a7bff', hole: '#e6e6e3', soft: .35 }],
  mapL: () => [{ r: [20.5, 337, 361, 259], rad: 30, z: .28, s: 1.08, dx: -.16, glow: '#39b54a', soft: .4, hole: '#ededeb' }],
  map: () => [{ r: [20.5, 337, 361, 259], rad: 30, z: .28, s: 1.08, dx: .16, glow: '#3ad43a', hole: '#0c0d0f' }],
  plan: () => [{ r: [20, 119.5, 362, 352], rad: 31, z: .28, s: 1.08, dx: .16, glow: '#9cc3ff', soft: .45, hole: '#ededeb' }],
  pr: d => [{ r: [16.5, 69, 369, 66], rad: 33, z: .3, s: 1.12, dx: -.18 * d, glow: '#ffbf1f', hole: '#000' }, { r: row(420.5), rad: 31, z: .16, s: 1.06, dx: -.1 * d, glow: '#ffb52e', hole: '#000' }],
  rulers: () => [{ r: [15.5, 616, 371, 124], rad: 26, z: .3, s: 1.1, dx: .18, glow: '#ff7a33', hole: '#000' }],
  badges: h => [{ r: [20.5, 134.5, 361, 227.5], rad: 24, z: .3, s: 1.1, dx: .17, glow: '#c7a8ff', soft: .5, hole: h }],
};

// E: one loud color per card, a real phone, shiny gym objects that run across cards.
export const popE = [
  card('e1-log', '#ff5a1f', [
    O('plate', 1320, 2480, 520, { c: '#17181b', ry: -.5, rx: .25, rz: -.3, label: '45' }),
    P(D + 'log', 650, 2310, 2900, { lift: up.log() }),
    T('Lift.\nTap.\nLogged.', 84, 110, 250),
    O('check', 1080, 400, 210, { c: '#35e06a', ry: -.35, rx: .1, rz: .1 }),
  ]),
  card('e2-map', '#c6f135', [
    O('plate', 0, 2480, 520, { c: '#17181b', ry: -.5, rx: .25, rz: -.3, label: '45' }),
    P(L + 'map', 700, 2220, 2750, { ...M, lift: up.mapL() }),
    T('Every\nmuscle.\nEvery week.', 84, 120, 204),
    O('bolt', 1110, 340, 190, { c: '#ff5a1f', ry: -.4, rz: -.15 }),
  ], { ink: '#12160a' }),
  card('e3-coach', '#2a6bff', [
    P(L + 'plan', 650, 2220, 2750, { lift: up.plan() }),
    T('Got 40\nminutes?\n<b>Get a plan.</b>', 84, 120, 204),
    O('star', 1130, 260, 150, { c: '#ffd84a', ry: .4, rz: .2 }),
    O('star', 1180, 2560, 150, { c: '#ffffff', ry: -.5, rz: -.2 }),
  ], { hi: '#ffd84a' }),
  card('e4-pr', '#ffbf1f', [
    P(D + 'pr', 640, 1230, 2280, { ...M, lift: up.pr(1) }),
    T('New PR?\nYou’ll know.', 84, 2440, 180),
    O('trophy', 1110, 2060, 270, { c: '#ffab00', ry: -.3, rx: .12, rz: -.12 }),
  ], { ink: '#1c1300' }),
  card('e5-rulers', '#17181b', [
    O('dumbbell', 1320, 2420, 470, { c: '#ff5a1f', ry: .45, rz: .6, rx: .2 }),
    P(D + 'rulers', 590, 1910, 2550, { lift: up.rulers() }),
    T('Slide it.\n<b>Don’t type it.</b>', 84, 120, 196),
  ], { hi: '#ff7a33' }),
  card('e6-form', '#ff8fb8', [
    O('dumbbell', 0, 2420, 470, { c: '#ff5a1f', ry: .45, rz: .6, rx: .2 }),
    P(D + 'form', 740, 1980, 2650, { ...M }),
    T('Check your\nform, rep by rep.', 84, 130, 156),
  ], { ink: '#2b0716' }),
  card('e7-badges', '#7b4dff', [
    P(L + 'badges', 670, 1230, 2280, { lift: up.badges('#ededeb') }),
    T('Get stronger.\n<b>Earn the badge.</b>', 84, 2450, 158),
    O('flame', 130, 2090, 200, { c: '#ff5a1f', ry: .35, rz: .08 }),
  ], { hi: '#ffd84a' }),
  card('e8-library', '#18c7a5', [
    P(L + 'library', 700, 2000, 2650, { ...M }),
    T('Find any lift\nin seconds.', 84, 120, 208),
    O('kettle', 130, 2560, 270, { c: '#17181b', ry: .5, rx: .15, rz: .15 }),
  ], { ink: '#03231c' }),
];

// F: white studio, like the saved mockup. Black phone, rounded black type, one colored pill.
const pill = (t, c) => `<i class="pill" style="background:${c}">${t}</i>`;
const white = (id, items, hi) => (items.forEach(i => i.t === 'text' && (i.css = { lineHeight: 1.13 }, i.y -= 20)), 0) || card(id, '#fafafa', items, { ink: '#0b0b0c', hi });
const CE = { erase: [[0, 0, 402, 23], [0, 43, 280, 14]] };
const S = { shadow: [-50, 60, 80, .22] };
const F = { yaw: 0, pitch: 0, roll: 0, shadow: [0, 50, 80, .24] }; // straight on
const B = 2350; // headline top when the phone sits above it
const library = ([x, y, h], tilt, dy = 0, mid) => [
  T(mid === 1 ? 'or use a library of' : 'A library of', [84, 88, 190][mid ?? 0], [120, 128, 108][mid ?? 0] + dy, [168, 146, 188][mid ?? 0], { tilt }),
  { t: 'icons', x: mid ? -24 : 0, y: 222 + dy, h: 640, gap: 3, sizes: [35, 32, 29, 26, 23, 20, 18], colors: ['#f04a10', '#e0246a', '#6a35f5', '#1557f0', '#078a99', '#12992b', '#ef8500'], words: [['100', 66, 590, 650, -38]], plus: [1226, 212, 32, 31], tilt },
  T('exercises', mid ? 124 : 84, (mid ? 848 : 832) + dy, 236, { tilt }),
  P(L + 'library', x, y, h, { yaw: 0, pitch: -44, roll: 0, persp: 11, shadow: [0, 60, 80, .26] })];
const chart = (n, x, y, w) => H(`<img src="/captures/light/chart-${n}.png" style="width:100%;display:block">`, { left: x + 'px', top: y + 'px', width: w + 'px', borderRadius: '96px', cornerShape: 'superellipse(1.45)', overflow: 'hidden', border: '4px solid #cfcfcd', boxShadow: '0 8px 22px rgba(0,0,0,.07)', boxSizing: 'border-box' });
const lean = [1450, 40, 2600, 1.15, 1.74];
const angled = (...extra) => [...extra, ...library([660, 2130, 2380], lean, 230, 1)];
const pillBox = 'display:flex;align-items:center;gap:30px;border-radius:120px;padding:22px 64px 26px 44px';
const newIcon = c => `<i style="width:1.15em;height:1.15em;display:block;background:${c};-webkit-mask:url(/captures/addexercise.svg) center/contain no-repeat"></i>`;
const top = (h, size = 128) => ({ ...H(h, { left: 0, top: '50px', width: '1320px', height: '170px', display: 'flex', justifyContent: 'center', alignItems: 'center', fontFamily: '"SF Pro Rounded"', fontWeight: 800, fontSize: size + 'px', letterSpacing: '-.02em', color: '#0b0b0c', whiteSpace: 'nowrap' }), x: 0, y: 50, tilt: lean });
const dot = 'font-style:normal;width:92px;height:92px;border-radius:50%;background:#ff5a1f;color:#fff;display:flex;align-items:center;justify-content:center;line-height:1;padding-bottom:8px;box-sizing:border-box';
export const popF = [
  white('f01-log', [P(D + 'log', 690, 2160, 3000, { ...S, lift: up.log() }), T(`Log a set\nin ${pill('one tap', '#ff5a1f')}`, 84, 150, 210)], '#ff5a1f'),
  white('f02-map', [P(L + 'map', 660, 1960, 2560, { ...F, lift: [{ r: [20.5, 337, 361, 259], rad: 30, z: .1, s: 1.12, glow: '#39b54a', soft: .3, hole: '#ededeb' }] }), T(`See every\n${pill('muscle', '#22b83a')} you hit`, 84, 150, 158)], '#22b83a'),
  card('f03-streak', '#000', [P(D + 'fire', 660, 1270, 2320, { ...F, shadow: [0, 0, 0, 0], frame: '#2c2d31', rim: 'even', mask: 'linear-gradient(#000 64%, transparent 75%)' }), T(`Keep the\n${pill('streak', '#ff5a1f')} alive`, 84, B - 20, 196, { css: { lineHeight: 1.13 } })]),
  white('f04-coach', [P(L + 'plan', 660, 1960, 2560, { ...F, lift: [{ r: [20, 119.5, 362, 352], rad: 31, z: .1, s: 1.12, glow: '#9cc3ff', soft: .35, hole: '#ededeb' }] }), T(`A ${pill('coach', '#2a6bff')} that\nknows your lifts`, 84, 150, 156)], '#2a6bff'),
  white('f05-pr', [P(D + 'pr', 660, 1215, 2240, { ...S, ...M, lift: up.pr(1) }), T(`Know when\nyou hit a ${pill('PR', '#ffab00')}`, 84, B + 20, 190)], '#ffab00'),
  white('f06-rulers', [P(L + 'rulers', 660, 900, 2560, { ...F, bare: 1, shadow: [0, 8, 14, .07], lift: [{ r: [15.5, 616, 371, 124], rad: 26, z: .1, s: 1.1, glow: '#ff7a33', soft: .3, hole: '#ededeb' }] }), T(`${pill('Slide it.', '#ff5a1f')}\nDon’t type it.`, 84, B + 20, 190)], '#ff5a1f'),
  white('f07-form', [P(D + 'form', 640, 2000, 2700, { ...S }), T(`Check your\n${pill('form', '#e83e7c')}`, 84, 150, 210)], '#e83e7c'),
  white('f08-progress', [P(L + 'deadlift', 660, 2000, 2560, { ...F, bare: 1, shadow: [0, 8, 14, .07] }), T(`Watch your\nlifts ${pill('climb', '#2a6bff')}`, 84, 150, 200)], '#2a6bff'),
  white('f08a-charts-stack', [...['deadlift-1rm', 'deadlift', 'deadlift-reps'].map((n, k) => chart(n, 84, [690, 1320, 2060][k], 1152, k)), T(`Watch your\nlifts ${pill('climb', '#2a6bff')}`, 84, 150, 200)], '#2a6bff'),
  white('f08b-charts-fan', [['deadlift-reps', 1070, 1690], ['deadlift', 755, 1790], ['deadlift-1rm', 440, 1890]].map(([n, x, y]) => P(L + n, x, y, 2000, { bare: 1, yaw: 28, pitch: -6, roll: 0, shadow: [26, 22, 30, .16] })).concat(T(`Watch your\nlifts ${pill('climb', '#2a6bff')}`, 84, 150, 200)), '#2a6bff'),
  white('f08d-charts-card', [P(L + 'deadlift2', 735, 1705, 2090, { ...A, shadow: [0, 0, 0, 0], lift: [{ shot: L + 'deadlift2-1rm', r: [0, 304, 396, 314], rad: 34, z: .4, s: 1.02, dx: -.68, dy: -1.14 }] }), T(`Watch your\nlifts ${pill('climb', '#2a6bff')}`, 84, 150, 200)], '#2a6bff'),
  white('f09-badges', [
    P(L + 'badge-medallions', 660, 1200, 2180, { ...F, lift: [{ r: [20.5, 144.5, 361, 190], rad: 28, z: .1, s: 1.18, soft: .4, hole: '#ededeb' }] }),
    T(`Get strong.\nEarn ${pill('badges', '#7b4dff')}`, 84, B, 180),
  ], '#7b4dff'),
  white('f10-library', library([660, 2130, 2380])),
  white('f12a-create-dashed', angled(top(`<span style="${pillBox};border:8px dashed #b9b9b7">${newIcon('#ff5a1f')}Create your own exercise</span>`, 94))),
  white('f12b-create-button', angled(top(`<span style="${pillBox};background:#0b0b0c;color:#fff;padding:26px 70px 30px 52px">${newIcon('#fff')}Create exercises</span>`, 116))),
  white('f12c-create-below', [...library([660, 2130, 2380], lean, 20, 2), { ...top(`<span style="${pillBox};border:8px dashed #b9b9b7">${newIcon('#ff5a1f')}or create your own</span>`, 98), x: 0, y: 1150, css: { ...top('').css, top: '1150px', fontSize: '76px' } }]),
];

// G: black and lime. Huge numbers behind the phone, lime fade, one line of type across all cards.
const LIME = '#d4ff2a', line = 'LIFT IT. LOG IT. BEAT IT.  ';
const neon = (n, id, shot, x, h, o = {}) => card(id, '#101112', [
  P(shot, x, 2010, 2650, { lift: [], shadow: [-40, 50, 90, .9], frame: '#4a4b50', ...o }),
  H('', { left: 0, right: 0, bottom: 0, height: '900px', background: `linear-gradient(transparent, ${LIME}e0 46%, ${LIME} 58%)` }),
  T(h, 84, 120, o.ts ?? 190),
  T(line.repeat(3), 60 - n * 1320, 2480, 300, { css: { color: '#101112', letterSpacing: '-.04em' } }),
], { hi: LIME });
export const popG = [
  neon(0, 'g1-log', D + 'log', 690, 'Log a set\nin <b>one tap.</b>', { lift: up.log() }),
  neon(1, 'g2-map', D + 'map', 630, 'Every <b>muscle.</b>\nEvery week.', { ...M, lift: [], ts: 172 }),
  neon(2, 'g3-coach', D + 'coach', 690, 'Got 40 min?\n<b>Get a plan.</b>', { ...CE }),
  neon(3, 'g4-pr', D + 'pr', 630, 'New <b>PR?</b>\nYou’ll know.', { ...M, lift: up.pr(1) }),
  neon(4, 'g5-form', D + 'form', 690, 'Check your\n<b>form.</b>'),
  neon(5, 'g6-badges', D + 'badges', 630, 'Get stronger.\n<b>Earn the badge.</b>', { ...M, ts: 160 }),
];

// iPhone Duo: bare screens, no device. Outer = closed phone (portrait), inner = open phone (landscape).
const duoCards = (name, state, [w, h], sw, top, ts, nl, pad) => [
  ['01-log', 'log', `Log a set${nl}in ${pill('one tap', '#ff5a1f')}`],
  ['02-charts', 'charts', `Watch your${nl}lifts ${pill('climb', '#2a6bff')}`],
  ['03-coach', 'coach', `A ${pill('coach', '#2a6bff')} that${nl}knows your lifts`],
  ['04-library', 'library', `${pill('100+', '#f04a10')} exercises${nl}or add your own`],
].map(([id, shot, text]) => card(`${name}-${id}`, '#fafafa', [
  P(`duo/${state}-${shot}`, w / 2, top + sw * (state === 'open' ? 2007 / 2853 : 2034 / 1398) / 2, sw / (state === 'open' ? 951 : 466) * 904, { ...F, bare: 1, shadow: [0, 8, 14, .07] }),
  T(text, pad, state === 'open' ? 84 : pad * .95, ts, { css: { lineHeight: 1.13 } }),
], { ink: '#0b0b0c', size: [w, h] }));
export const popDuo = [...duoCards('duo-outer', 'closed', [1398, 2034], 1160, 540, 158, '\n', 100), ...duoCards('duo-inner', 'open', [2853, 2007], 2220, 384, 168, ' ', 150)];
export const pops = [...popE, ...popF, ...popG, ...popDuo];
