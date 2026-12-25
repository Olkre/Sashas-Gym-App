// Crops are in simulator points (402 x 874). `lift` planes are cut from the same capture.
// yaw/pitch/roll in degrees; x/y/scale place the phone on the card.
export const night = [
  { id: '01-log', shot: 'dark/log', h: 'Log a set\nin <b>one tap.</b>', p: 'Your next set is already filled in.',
    bg: '#0a0503', hi: '#ff7a33', light: ['#ff5a0a', 50, 60], yaw: -16, pitch: 4, roll: 3, x: .02, y: -1.16, dist: 16.8,
    lift: [{ r: [15.5, 348.5, 371, 64], rad: 31, z: .62, s: 1.16, glow: '#5a7bff' }] },
  { id: '02-pr', shot: 'dark/pr', h: 'Know when you\n<b>beat your best.</b>', p: 'New records pop up as you log them.',
    bg: '#0a0702', hi: '#ffb52e', light: ['#f09a00', 50, 52], yaw: 15, pitch: 4, roll: -3, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [16.5, 69, 369, 66], rad: 33, z: .6, s: 1.12, dx: -.17, glow: '#ffb52e' }, { r: [15.5, 420.5, 371, 64], rad: 31, z: .4, s: 1.08, glow: '#ffb52e' }] },
  { id: '03-map', shot: 'dark/map', h: 'See every\n<b>muscle you hit.</b>', p: 'Your whole week on one body map.',
    bg: '#020803', hi: '#4be04b', light: ['#1fb92f', 50, 58], yaw: -13, pitch: 3, roll: 2, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [20.5, 337, 361, 259], rad: 30, z: .7, s: 1.15, glow: '#3ad43a' }] },
  { id: '04-coach', shot: 'dark/coach', h: 'A coach that\n<b>knows your lifts.</b>', p: '“Plan my next workout. I have 40 minutes.”',
    bg: '#02050c', hi: '#4da3ff', light: ['#0f6bff', 50, 56], yaw: 14, pitch: 3, roll: -2, x: 0, y: -1.16, dist: 16.8,
    erase: [[0, 0, 402, 23], [0, 43, 280, 14]],
    lift: [{ r: [16, 116, 370, 257], rad: 22, z: .3, s: 1.02, dx: -.07, dy: .005, glow: '#1d6dff' }, { r: [16, 385, 370, 46], rad: 23, z: .6, s: 1.13, dx: -.15, dy: .01, glow: '#1d8dff' }] },
  { id: '05-rulers', shot: 'dark/rulers', h: 'Slide it.\n<b>Don’t type it.</b>', p: 'Set weight and reps with your thumb.',
    bg: '#0a0503', hi: '#ff7a33', light: ['#ff5a0a', 50, 62], yaw: -22, pitch: 5, roll: 4, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [15.5, 616, 371, 124], rad: 26, z: .62, s: 1.14, glow: '#ff7a33' }] },
  { id: '06-form', shot: 'dark/form', h: 'Check your form\n<b>rep by rep.</b>', p: 'Film a set and see your joints tracked.',
    bg: '#04060a', hi: '#ff7a33', light: ['#3c5f9c', 50, 52], yaw: 13, pitch: 3, roll: -2, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [95, 146, 216, 250], rad: 26, z: .5, s: 1.42, dx: -.12, dy: .12, glow: '#ff7a33' }] },
  { id: '07-badges', shot: 'dark/badges', h: 'Get stronger.\n<b>Earn the badge.</b>', p: 'Streaks, big lifts and total weight moved.',
    bg: '#06040c', hi: '#b79cff', light: ['#7a4dff', 50, 54], yaw: -14, pitch: 3, roll: 2, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [20.5, 134.5, 361, 227.5], rad: 24, z: .7, s: 1.12, dx: .16, glow: '#8d63ff' }] },
  { id: '08-library', shot: 'dark/library', h: 'Find any lift\n<b>in seconds.</b>', p: 'Browse by muscle, or search by name.',
    bg: '#0a0307', hi: '#ff6f9c', light: ['#d81f62', 50, 58], yaw: 13, pitch: 3, roll: -2, x: 0, y: -1.16, dist: 16.8,
    lift: [{ r: [20.5, 216, 115, 88], rad: 20, z: .55, s: 1.08, dx: -.16, glow: '#ff6f9c' }, { r: [142.5, 216, 115, 88], rad: 20, z: .55, s: 1.08, dx: -.1, glow: '#b07cff' }, { r: [264.5, 216, 115, 88], rad: 20, z: .55, s: 1.08, dx: -.04, glow: '#5fa0ff' }] },
];

// Flat crops: [capture, [x, y, w, h] in points, left, top, width in px, options]
const L = 'light/', D = 'dark/';
const row = (y) => [15.5, y, 371, 64];

// Style B, daylight: the app's own page color, left-aligned titles, controls at full size.
const day = (id, h, p, o) => ({ id, style: 'day', h, p, bg: '#ededeb', hi: '#db5214', sub: '#6b6b69', light: ['#ffffff', 0, 0], dist: 16.8, x: 0, y: -1.16, ...o });
export const daylight = [
  day('b1-log', 'Log a set\nin <b>one tap.</b>', 'Your next set is already filled in.', { shot: L + 'log', yaw: -14, pitch: 4, roll: 2.5,
    lift: [{ r: row(348.5), rad: 31, z: .62, s: 1.13, dx: .05, glow: '#7aa8ff', soft: .3 }] }),
  day('b2-map', 'See every\n<b>muscle you hit.</b>', 'Your whole week on one body map.', { crops: [[L + 'map', [90, 388, 99, 194], 10, 1200, 650, { blend: 1 }], [L + 'map', [212, 388, 99, 194], 660, 1200, 650, { blend: 1 }], [L + 'map', [32, 224, 338, 98], 40, 730, 1240, { blend: 1 }]] }),
  day('b3-pr', 'Know when you\n<b>beat your best.</b>', 'New records pop up as you log them.', { crops: [[L + 'pr', row(204.5), 40, 1120, 1240, { rad: 31 }], [L + 'pr', row(276.5), 40, 1362, 1240, { rad: 31 }], [L + 'pr', row(348.5), 40, 1604, 1240, { rad: 31 }], [L + 'pr', row(420.5), 40, 1846, 1240, { rad: 31, shadow: 1 }], [L + 'pr', row(492.5), 40, 2088, 1240, { rad: 31 }], [L + 'pr', [0, 670, 402, 170], 0, 2370, 1320, {}], [L + 'pr', [16.5, 69, 369, 66], 24, 760, 1272, { rad: 33, shadow: 1 }]] }),
  day('b4-progress', 'Watch your\n<b>lifts climb.</b>', 'Every deadlift, next to the last one.', { crops: [[L + 'deadlift', [0, 125, 402, 749], 0, 670, 1320, {}]] }),
  day('b5-coach', 'A coach that\n<b>knows your lifts.</b>', 'Say how long you have. Get a plan.', { crops: [[L + 'plan', [20, 119.5, 362, 352], 40, 900, 1240, { rad: 31, shadow: 1 }], [L + 'coach', [0, 612, 402, 84], 0, 2230, 1320, {}]], bubble: 'Plan my next workout. I have 40 minutes.' }),
  day('b6-rulers', 'Slide it.\n<b>Don’t type it.</b>', 'Set weight and reps with your thumb.', { crops: [[L + 'rulers', row(348.5), 40, 790, 1240, { rad: 31 }], [L + 'rulers', row(420.5), 40, 1032, 1240, { rad: 31 }], [L + 'rulers', [15.5, 488, 371, 124], 40, 1270, 1240, { rad: 10 }], [L + 'rulers', [15.5, 616, 371, 124], 40, 1706, 1240, { rad: 26, shadow: 1 }], [L + 'rulers', [15.5, 748, 371, 64], 40, 2150, 1240, { rad: 31 }]] }),
  day('b7-form', 'Check your form\n<b>rep by rep.</b>', 'Film a set and see your joints tracked.', { shot: L + 'form', yaw: 13, pitch: 3, roll: -2, lift: [] }),
  day('b8-badges', 'Get stronger.\n<b>Earn the badge.</b>', 'Streaks, big lifts and total weight moved.', { crops: [[L + 'unlock', [0, 220, 402, 345], 0, 1690, 1320, { blend: 1, fade: 1 }], [L + 'badges', [20.5, 134.5, 361, 227.5], 30, 830, 1260, { rad: 24, shadow: 1, rot: -5 }]] }),
];

// Style C, posters: flat color, oversized controls, no device at all.
const pos = (id, bg, h, o) => ({ id, style: 'poster', bg, h, p: '', hi: '#fff', sub: '#fff', light: ['#ffffff', 0, 0], ...o });
export const posters = [
  pos('c1-log', '#f2571b', 'One tap.\nSet logged.', { crops: [[L + 'log', row(204.5), -20, 420, 1360, { rad: 31, rot: -7 }], [L + 'log', row(276.5), -20, 720, 1360, { rad: 31, rot: -7 }], [L + 'log', [15.5, 421, 371, 64], -20, 1400, 1360, { rad: 31, rot: -7 }], [L + 'log', row(348.5), -50, 1040, 1420, { rad: 31, rot: -7, shadow: 2 }]] }),
  pos('c2-map', '#c9ee3f', 'Every muscle.\nEvery week.', { ink: '#10140a', crops: [[L + 'map', [90, 388, 99, 194], 10, 380, 650, { blend: 1 }], [L + 'map', [212, 388, 99, 194], 660, 380, 650, { blend: 1 }]] }),
  pos('c3-pr', '#ffb81f', 'New PR?\nYou’ll know.', { ink: '#1c1300', crops: [[D + 'pr', row(348.5), -20, 900, 1360, { rad: 31, rot: 6 }], [D + 'pr', row(420.5), -30, 1220, 1380, { rad: 31, rot: 6, shadow: 2 }], [D + 'pr', [16.5, 69, 369, 66], -30, 480, 1380, { rad: 33, rot: 6, shadow: 2 }]] }),
  pos('c4-coach', '#2b7bff', 'Got 40 minutes?\nGet a plan.', { crops: [[L + 'plan', [20, 119.5, 362, 352], 50, 360, 1220, { rad: 31, rot: 3, shadow: 2 }]] }),
  pos('c5-rulers', '#111214', 'Slide it.\nDon’t type it.', { crops: [[D + 'rulers', [15.5, 488, 371, 124], -10, 480, 1340, { rad: 26, rot: -6 }], [D + 'rulers', [15.5, 616, 371, 124], -30, 1040, 1380, { rad: 26, rot: -6, shadow: 2 }]] }),
  pos('c6-badges', '#7b5cff', 'Get stronger.\nEarn the badge.', { crops: [[D + 'badges', [20.5, 134.5, 361, 227.5], -20, 340, 1250, { rad: 24, rot: -8, shadow: 2 }], [L + 'badges', [20.5, 134.5, 361, 227.5], 60, 1120, 1250, { rad: 24, rot: 5, shadow: 2 }]] }),
];

// Style D, training card: the holographic profile card, stretched over the whole page.
const holo = (n, id, h, p, o) => ({ id, style: 'holo', n, h, p, bg: '#e9e2f6', hi: '#4a3fd6', sub: '#3a3f63', light: ['#ffffff', 0, 0], dist: 16.8, x: 0, y: -1.34, ...o });
export const holos = [
  holo('01', 'd1-log', 'Log a set\nin <b>one tap.</b>', 'Your next set is already filled in.', { shot: L + 'log', yaw: -14, pitch: 4, roll: 2.5, lift: [{ r: row(348.5), rad: 31, z: .62, s: 1.12, dx: .05, glow: '#7a6cff', soft: .35 }] }),
  holo('02', 'd2-map', 'See every\n<b>muscle you hit.</b>', 'Your whole week on one body map.', { shot: L + 'map', yaw: 13, pitch: 3, roll: -2, lift: [{ r: [20.5, 337, 361, 259], rad: 30, z: .6, s: 1.06, dx: -.12, glow: '#6f8cff', soft: .35 }] }),
  holo('03', 'd3-progress', 'Watch your\n<b>lifts climb.</b>', 'Every deadlift, next to the last one.', { shot: L + 'deadlift', yaw: 13, pitch: 3, roll: -2, lift: [] }),
  holo('04', 'd4-coach', 'A coach that\n<b>knows your lifts.</b>', 'Say how long you have. Get a plan.', { crops: [[L + 'plan', [20, 119.5, 362, 352], 60, 1030, 1200, { rad: 31, shadow: 1 }]], bubble: 'Plan my next workout. I have 40 minutes.' }),
  holo('05', 'd5-rulers', 'Slide it.\n<b>Don’t type it.</b>', 'Set weight and reps with your thumb.', { shot: L + 'rulers', yaw: -18, pitch: 4, roll: 3, lift: [{ r: [15.5, 616, 371, 124], rad: 26, z: .6, s: 1.1, dx: .1, glow: '#db5214', soft: .35 }] }),
  holo('06', 'd6-badges', 'Get stronger.\n<b>Earn the badge.</b>', 'Streaks, big lifts and total weight moved.', { crops: [[D + 'badges', [20.5, 134.5, 361, 227.5], 40, 1080, 1240, { rad: 24, rot: -4, shadow: 2 }]] }),
];
import { pops } from './pop.js';
export const cards = [...night, ...daylight, ...posters, ...holos, ...pops];
