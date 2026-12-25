// Timeline of the hero's looping phone demo. It follows the App Store header
// video (tools/appstore-video/timeline.js): one loop of T seconds, four beats,
// and two full turns of the phone. The screen changes while its back faces you.

export const T = 13.7;

const cl = (x: number, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const p = (t: number, a: number, d: number) => cl((t - a) / d);
const bez = (x1: number, y1: number, x2: number, y2: number) => (x: number) => {
	let lo = 0;
	let hi = 1;
	let m = 0;
	for (let i = 0; i < 30; i++) {
		m = (lo + hi) / 2;
		if (3 * (1 - m) ** 2 * m * x1 + 3 * (1 - m) * m * m * x2 + m ** 3 < x) lo = m;
		else hi = m;
	}
	return 3 * (1 - m) ** 2 * m * y1 + 3 * (1 - m) * m * m * y2 + m ** 3;
};
export const out = bez(0.23, 1, 0.32, 1);
export const io = bez(0.77, 0, 0.175, 1);
const mix = (a: number, b: number, k: number) => a + (b - a) * k;

export const K = {
	touch: 1.15,
	tap: 1.55,
	drop: 1.64,
	swap: 2.8,
	slide: 3.1,
	release: 5.85,
	pan: 5.95,
	toast: 6.65,
	toastEnd: 8.85,
	spin1: 9.2,
	spin2: 12.65,
	spinD: 0.95,
};

/** Where the loop starts on first view: the first title has just settled. */
export const ENTRY = K.spin2 + 1.15;

export type ShotId = "log" | "sl" | "pr2" | "map";

/** Each clip starts at a beat; `at` is the clip time at that beat in seconds. */
export const clips: Record<ShotId, { start: number; at: number; max?: number }> = {
	log: { start: K.tap + 0.06, at: 23 / 60 },
	sl: { start: K.slide, at: 0, max: 165 / 60 },
	pr2: { start: K.release, at: 0 },
	map: { start: K.spin1 + 1.15, at: 0 },
};

export interface Lift {
	r: [number, number, number, number];
	rad: number;
	z: number;
	s: number;
	dx: number;
	glow: string;
	hole: string;
	k: number;
	press?: number;
}

export interface Frame {
	/** Clips to draw, bottom first: id, clip time (or null to hold the first frame), opacity. */
	screens: [ShotId, number | null, number][];
	dim: number;
	lifts: Partial<Record<"log" | "slide" | "toast" | "map", Lift>>;
	touch: { x: number; y: number; r: number; a: number };
	yaw: number;
	/** 0 → 1 during the first turn, 1 → 0 during the second. */
	spin: number;
	/** Which title is showing, for screen readers. */
	beat: number;
}

const row = (y: number): [number, number, number, number] => [15.5, y, 371, 64];

export function frame(t: number): Frame {
	const s1 = io(p(t, K.spin1, K.spinD));
	const s2 = io(p(t, K.spin2, K.spinD));
	const back = t > K.spin1 && s1 > 0.5 && s2 <= 0.5;
	const yaw = -28 - 360 * s1 - 360 * s2;
	const pr = t >= K.pan;
	const slK = out(p(t, K.slide + 0.62, 0.5)) * (1 - io(p(t, K.release - 0.3, 0.3)));
	const toastK = out(p(t, K.toast + 0.35, 0.6)) * (1 - out(p(t, K.toastEnd, 0.35)));
	const press = p(t, K.tap, 0.1) * (1 - p(t, K.tap + 0.1, 0.25));
	const logK =
		t < K.spin1
			? 1 - out(p(t, K.drop, 0.45))
			: s2 > 0.999
				? 1
				: out(p(t, K.spin2 + 0.55, T - K.spin2 - 0.6));
	const mapK = t < K.spin2 ? out(p(t, K.spin1 + 0.7, 0.7)) * (1 - out(p(t, K.spin2 - 0.3, 0.4))) : 0;
	const clipT = (id: ShotId) => {
		const c = clips[id];
		const v = t - c.start + c.at;
		return Math.max(0, c.max ? Math.min(c.max, v) : v);
	};

	let screens: Frame["screens"];
	if (back) screens = [["map", clipT("map"), 1]];
	else if (t >= K.spin2) screens = [["log", null, 1]];
	else if (t >= K.release) screens = [["pr2", clipT("pr2"), 1]];
	else screens = [
		["log", t < clips.log.start - clips.log.at ? null : clipT("log"), 1],
		["sl", clipT("sl"), p(t, K.swap, 0.3)],
	];

	const lifts: Frame["lifts"] = {};
	if (back) {
		lifts.map = { r: [20.5, 337, 361, 259], rad: 30, z: 0.28, s: 1.07, dx: -0.14, glow: "#39b54a", hole: "#ededeb", k: mapK };
	} else {
		lifts.log = { r: row(348.5), rad: 31, z: 0.3, s: 1.1, dx: 0.16, glow: "#5a7bff", hole: "#000", k: logK, press };
		if (t > K.slide && t < K.release)
			lifts.slide = { r: [26.3, 310.3, 256, 111.7], rad: 28, z: 0.3, s: 1.14, dx: 0.1, glow: "#ff7a33", hole: "#101012", k: slK };
		if (pr && t < K.spin1 + 0.5)
			lifts.toast = { r: [16.5, 69, 369, 66], rad: 33, z: 0.3, s: 1.1, dx: 0.16, glow: "#ffbf1f", hole: "#000", k: toastK };
	}

	const ta = p(t, K.touch, 0.25) * (1 - p(t, K.tap + 0.12, 0.2));
	const sx = p(t, K.slide + 1.2, 0.95);
	const sa = p(t, K.slide + 0.1, 0.25) * (1 - p(t, K.release - 0.05, 0.2));
	const touch =
		sa > 0
			? { x: mix(152, 211, sx), y: 458, r: 22, a: sa * 0.75 }
			: { x: 313, y: 380, r: mix(26, 21, press), a: ta };
	const dim = p(t, K.slide + 0.33, 0.3) * (1 - p(t, K.release + 0.1, 0.2));
	const beat = back ? 3 : t >= K.spin2 || t < K.swap ? 0 : t < K.pan ? 1 : 2;
	return { screens, dim, lifts, touch, yaw, spin: s1 - s2, beat };
}

// Words blur in with a stagger and blur out together.
type Word = (t: number, n: number) => [opacity: number, blur: number, scale: number];
const word = (tin: number, tout: number, wrap = false): Word => (t, n) => {
	if (wrap) {
		const a = out(p(t, tin + n * 0.08, 0.45));
		if (t > T / 2) return [a, 18 * (1 - a), mix(0.94, 1, a)];
	}
	const i = wrap ? 1 : out(p(t, tin + n * 0.08, 0.45));
	const o = p(t, tout + n * 0.03, 0.2);
	return [i * (1 - o), 18 * (1 - i) + 16 * o, mix(0.94, 1, i)];
};

/** `|` separates words, `\n` lines; `#rrggbb` starts a colored pill. */
export const titles: { text: string; word: Word }[] = [
	{ text: "Log a |set\nin |#ff5a1fone tap", word: word(K.spin2 + 0.42, K.swap, true) },
	{ text: "Slide to\n#7b4dffadjust", word: word(K.swap + 0.3, K.pan - 0.05) },
	{ text: "Beat |your\n#ffab00PR", word: word(K.toast - 0.05, K.spin1) },
	{ text: "See every\n|#22b83amuscle\nyou |hit", word: word(K.spin1 + 0.55, K.spin2) },
];

export const plainTitles = ["Log a set in one tap", "Slide to adjust", "Beat your PR", "See every muscle you hit"];

/** Steps for the switcher: where each starts in the loop, and where a jump lands. */
const stepStarts = [K.spin2 + 0.5 - T, K.swap, K.pan, K.spin1 + 0.5, K.spin2 + 0.5];
export const stepTargets = [0.3, K.swap + 0.9, K.toast + 0.05, K.spin1 + 1.0];
export const stepLabels = ["Log", "Adjust", "PR", "Muscles"];

/** Current step and how far through it the loop is, 0 to 1. */
export function stepAt(t: number): [step: number, progress: number] {
	const x = t >= stepStarts[4] ? t - T : t;
	for (let i = 0; i < 4; i++) {
		if (x < stepStarts[i + 1]) return [i, cl((x - stepStarts[i]) / (stepStarts[i + 1] - stepStarts[i]))];
	}
	return [0, 0];
}

/** A step's taps on the app, `at` ms after the step's screen is up. */
type WebAction = { click: string; text?: string; at: number } | { swipe: string; distance: number; at: number };
type WebStep = {
	label: string;
	path: string;
	/** Scroll the page so this sits at the top. */
	anchor: string | null;
	/** Pixels the page scrolls down slowly while the step shows. */
	drift: number;
	/** Show the exercise sheet over the workout. */
	sheet: boolean;
	/** Scroll the open sheet to this. */
	sheetAnchor?: string;
	actions: readonly WebAction[];
	/** One line under the current step in the switcher. */
	hint: string;
	title: string;
	plain: string;
};

/**
 * The live web app variant: the phone runs sgym.fyi/app and walks through one workout in order:
 * see what to train, start, train with a friend, log a set, adjust one, and look back.
 */
export const webSteps: readonly WebStep[] = [
	{ label: "Plan", path: "/app/", anchor: null, drift: 300, sheet: false, actions: [], hint: "See what to train this week", title: "Know what\nto |#7b4dfftrain", plain: "Know what to train" },
	{ label: "Start", path: "/app/", anchor: null, drift: 0, sheet: false, actions: [{ click: ".hm-action", at: 1500 }], hint: "One tap, the timer runs", title: "Start a\n|#ff5a1fworkout", plain: "Start a workout" },
	{ label: "Share", path: "/app/session", anchor: null, drift: 0, sheet: true, actions: [{ click: 'dialog[open] [data-workout-side="partner"]', at: 950 }], hint: "Train with a friend", title: "Train\n|#22b83atogether", plain: "Train together" },
	{ label: "Log", path: "/app/session", anchor: null, drift: 0, sheet: true, actions: [{ click: '[aria-label="Log suggested set"]', at: 2400 }], hint: "One tap per set", title: "Log a |set\nin |#ff5a1fone tap", plain: "Log a set in one tap" },
	{ label: "Adjust", path: "/app/session", anchor: null, drift: 0, sheet: true, actions: [{ swipe: 'dialog[open] [aria-label="Edit weight, 270 pounds"]', distance: 52, at: 1450 }], hint: "Swipe to fix reps or weight", title: "Adjust it\nwith a |#ffab00swipe", plain: "Adjust it with a swipe" },
	{ label: "History", path: "/app/session", anchor: null, drift: 0, sheet: true, sheetAnchor: ".ios-bar", actions: [{ click: "dialog[open] button", text: "1RM", at: 2600 }], hint: "Watch your 1RM climb", title: "See what's\n|#007affstronger", plain: "See what's stronger" },
];
/** Seconds on each web step before the phone turns to the next. */
export const WEB_DWELL = 6.5;
