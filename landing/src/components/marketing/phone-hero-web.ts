// The phone screen for the live web app variant of the hero: sgym.fyi/app in an
// iframe under an iOS status bar, driven from the hero's step switcher.
import controlStyles from "./phone-controls.css?inline";
import { webSteps } from "./phone-hero-timeline";
import { createTouchIndicator } from "./phone-touch";

const THEME_KEY = "sgym-theme-v2";

/** iPhone safe areas in points: under the status bar, and over the home indicator. */
const SAFE = { top: 54, bottom: 34 };

/** Layout adjustments for the web app inside the simulated phone. */
const INJECTED_CSS = `
.hm-guest-note, [data-sidebar="trigger"] { display: none !important; }
/* Dashboard geometry at the native 402 pt width. */
@media (max-width: 440px) {
	.dash .hm-main#home { padding-top: calc(var(--demo-safe-top) + 8px); }
	.hm-calendar .hm-calendar-grid { margin-top: 16px; }
	.hm .hm-map { padding-block: 17px; }
	.hm-targets .hm-target { gap: 8px; padding: 10px 9px; }
	.hm-targets .hm-target-name { font-size: 15px; }
	.detail-page .session-body-map.is-live .body-map-figure { padding-top: 10px; }
	.detail-page .session-body-map.is-live .body-map-figure svg { height: 186px; }
	.detail-page .session-body-map.is-live { padding-bottom: 12px; }
	.detail-page:has(.session-body-map.is-live) .session-elapsed { flex-grow: 1.1; }
}
/* Mask the transparent gutter before the iframe is scaled. A rectangular
   clip can still expose a bright WebGL texture edge at fractional zoom. */
.sgym-streak-fire {
	mask: linear-gradient(black, black) center / calc(100% - 16px) calc(100% - 12px) no-repeat;
}
/* Keep the timer and close control above the scrolling log. The title folds
   into the toolbar once the full-size heading has passed underneath. */
.exercise-pager[open] {
	inset-block-start: calc(var(--demo-safe-top) + 8px);
}
.exercise-pager[open] .session-sheet-status-tint { height: calc(var(--demo-safe-top) + 8px); }
.exercise-pager[open] .session-sheet-header {
	position: sticky;
	top: 0;
	z-index: 20;
	flex: none;
	background: transparent;
}
.session-sheet-header::before {
	content: "";
	position: absolute;
	inset: -12px -16px -18px;
	z-index: -1;
	pointer-events: none;
	background: linear-gradient(var(--ios-page) 20%, color-mix(in srgb, var(--ios-page) 82%, transparent) 75%, transparent);
	backdrop-filter: blur(12px);
	-webkit-backdrop-filter: blur(12px);
	mask-image: linear-gradient(black 65%, transparent);
}
.exercise-pager[open] .session-sheet-header::after {
	content: "";
	position: absolute;
	inset: -12px -16px -26px;
	z-index: -1;
	pointer-events: none;
	background: linear-gradient(var(--ios-page) 14%, transparent 100%);
}
.session-sheet-header .session-sheet-spacer { min-width: 0; }
.session-sheet-header .session-sheet-spacer::after {
	content: attr(data-title);
	display: block;
	text-align: center;
	text-overflow: ellipsis;
	white-space: nowrap;
	overflow: hidden;
	font: 600 17px/1.2 system-ui, sans-serif;
	opacity: 0;
}
.session-sheet-spacer[data-compact]::after { opacity: 1; }
@media (prefers-reduced-motion: no-preference) {
	.session-sheet-spacer::after { transition: opacity 200ms ease; }
	.exercise-pager[open] .session-sortable-set:last-child .session-set-row { animation: hero-set-in 320ms cubic-bezier(.2,.8,.2,1); }
}
@keyframes hero-set-in { from { opacity: 0; transform: translateY(8px) scale(.985); } }
/* Match the iOS workout toolbar, above the scroll-edge blur and below the status icons. */
.detail-page .detail-nav:has(.session-features) {
	position: sticky;
	top: 0;
	z-index: 20;
	width: 100%;
	padding: calc(var(--demo-safe-top) + 8px) 16px 10px;
	background: linear-gradient(var(--ios-page) 50%, transparent);
	pointer-events: none;
}
.detail-nav .detail-back, .detail-nav .session-features { pointer-events: auto; }
html { scrollbar-width: none; }
::-webkit-scrollbar { display: none; }
/* The set editor focuses and selects its first field on open. Until the visitor touches the
   screen, hide that selection and caret so the demo reads as a still app screen. */
html.hero-idle ::selection { background: transparent !important; color: inherit !important; }
html.hero-idle input, html.hero-idle textarea { caret-color: transparent !important; }
`;

const STATUS_ICONS = `
<svg width="19" height="12" viewBox="0 0 19 12" fill="currentColor" aria-hidden="true"><rect x="0" y="8" width="3.2" height="4" rx="1"/><rect x="5" y="5.5" width="3.2" height="6.5" rx="1"/><rect x="10" y="3" width="3.2" height="9" rx="1"/><rect x="15" y="0" width="3.2" height="12" rx="1"/></svg>
<svg width="17" height="12" viewBox="0 0 17 12" fill="currentColor" aria-hidden="true"><path d="M.45 3.36a11.5 11.5 0 0 1 16.1 0q.24.24 0 .48l-1.33 1.35q-.23.23-.47 0a9 9 0 0 0-12.5 0q-.24.23-.47 0L.45 3.84q-.24-.24 0-.48ZM3.3 6.26a7.45 7.45 0 0 1 10.4 0q.24.24 0 .48l-1.34 1.35q-.22.22-.46 0a4.95 4.95 0 0 0-6.8 0q-.24.22-.46 0L3.3 6.74q-.24-.24 0-.48ZM6.14 9.15a3.4 3.4 0 0 1 4.72 0q.23.23 0 .47l-2.1 2.15q-.26.26-.52 0l-2.1-2.15q-.23-.24 0-.47Z"/></svg>
<svg width="27" height="13" viewBox="0 0 27 13" fill="none" aria-hidden="true"><rect x=".5" y=".5" width="23" height="12" rx="3.8" stroke="currentColor" opacity=".4"/><rect x="2" y="2" width="20" height="9" rx="2.5" fill="currentColor"/><path d="M25 4.5v4c.8-.3 1.4-1.1 1.4-2s-.6-1.7-1.4-2Z" fill="currentColor" opacity=".45"/></svg>`;

/**
 * An iframe has no safe areas, so the app's env(safe-area-inset-*) are all 0 there.
 * Rewrite them to the iPhone's, so the app lays itself out under the status bar like on iOS.
 */
function patchSafeAreas(doc: Document) {
	const done = new WeakSet<CSSStyleSheet>();
	const fix = (value: string) =>
		value
			.replace(/env\(\s*safe-area-inset-top\s*(,[^)]*)?\)/g, `${SAFE.top}px`)
			.replace(/env\(\s*safe-area-inset-bottom\s*(,[^)]*)?\)/g, `${SAFE.bottom}px`);
	const walk = (rules: CSSRuleList) => {
		for (const rule of Array.from(rules)) {
			// Rewrite the whole declaration: shorthands with env() (padding: ...) hide their longhands.
			if ("style" in rule) {
				const st = (rule as CSSStyleRule).style;
				if (st.cssText.includes("safe-area-inset")) st.cssText = fix(st.cssText);
			}
			if ("cssRules" in rule) walk((rule as CSSGroupingRule).cssRules);
		}
	};
	const run = () => {
		for (const sheet of Array.from(doc.styleSheets)) {
			if (done.has(sheet)) continue;
			try {
				walk(sheet.cssRules);
				done.add(sheet);
			} catch {
				// Not loaded yet, or another origin.
			}
		}
	};
	run();
	// Routes load their own CSS later.
	new MutationObserver(run).observe(doc.head, { childList: true, subtree: true, characterData: true });
	doc.addEventListener("load", run, true);
}

/** `press` hears presses on the app, from -1 to 1 across the screen; `release` when let go. */
export function createWebScreen(touch: { press: (nx: number, ny: number) => void; release: () => void }) {
	const el = document.createElement("div");
	el.className = "phone-web-screen";
	el.innerHTML = `<div class="phone-web-home" aria-hidden="true"></div><div class="phone-web-status"><span>9:41</span><span style="display:flex;gap:6px;align-items:center">${STATUS_ICONS}</span></div><div class="phone-web-island"></div><div class="phone-web-glass"></div>`;
	// The demo's own taps and swipes show a finger on the screen.
	const finger = createTouchIndicator(el);
	let dragging = false;

	// The app opens in demo mode (sample data, nothing saved) and reads its theme at start:
	// light, like the iOS Home clips. The theme is the visitor's own /app setting, so it goes
	// back when the page closes.
	const savedTheme = localStorage.getItem(THEME_KEY);
	localStorage.setItem(THEME_KEY, "light");
	addEventListener("pagehide", () => {
		savedTheme === null ? localStorage.removeItem(THEME_KEY) : localStorage.setItem(THEME_KEY, savedTheme);
	});

	const frame = document.createElement("iframe");
	frame.title = "Sasha's Gym web app";
	frame.loading = "eager";
	frame.src = `${webSteps[0].path}?demo`;
	el.insertBefore(frame, el.firstChild);

	let markReady = () => {};
	// Resolves once the app has drawn its first screen, or after a while regardless.
	const ready = new Promise<void>((ok) => {
		markReady = ok;
		setTimeout(ok, 9000);
	});
	let doc: Document | null = null;
	let win: Window | null = null;
	let step = 0;
	let from = 0;
	let to = 0;
	let userAt = 0;

	const top = () => {
		const a = webSteps[step].anchor;
		const target = a && doc?.querySelector(a);
		if (!target) return 0;
		const toolbarHeight = doc?.querySelector(".detail-nav:has(.session-features)")?.getBoundingClientRect().height ?? 0;
		return Math.max(0, target.getBoundingClientRect().top + (win?.scrollY ?? 0) - toolbarHeight - 8);
	};

	frame.addEventListener("load", () => {
		try {
			doc = frame.contentDocument;
			win = frame.contentWindow;
		} catch {
			return; // Another origin: the app still shows, without steps.
		}
		if (!doc || !win) return;
		const style = doc.createElement("style");
		style.textContent = INJECTED_CSS + controlStyles;
		doc.documentElement.style.setProperty("--demo-safe-top", `${SAFE.top}px`);
		patchSafeAreas(doc);
		doc.head.append(style);
		// Match the status bar to the app's background.
		const paint = () => {
			const bgc = getComputedStyle(doc!.body).backgroundColor;
			if (!bgc || bgc === "rgba(0, 0, 0, 0)") return;
			el.style.background = bgc;
			el.style.setProperty("--app-bg", bgc);
			// Dark text on a light app, like iOS.
			const c = document.createElement("canvas").getContext("2d")!;
			c.fillStyle = bgc;
			c.fillRect(0, 0, 1, 1);
			const [r, g, b] = c.getImageData(0, 0, 1, 1).data;
			el.classList.toggle("is-light", r * 0.3 + g * 0.59 + b * 0.11 > 140);
		};
		paint();
		setTimeout(paint, 600);
		// Let the fire sweep behind the status icons all the way to the bezel.
		new MutationObserver(() => {
			el.classList.toggle("has-fire", !!doc?.querySelector(".sgym-start-fire"));
		}).observe(doc.body, { childList: true });
		// With a sheet open the page behind is dimmed: the status bar takes the dimmed color, so
		// its fade doesn't draw a pale band over the dim.
		let heading: HTMLElement | null = null;
		let titleObserver: IntersectionObserver | undefined;
		const sheet = () => {
			const dialog = doc!.querySelector("dialog[open]");
			el.classList.toggle("has-sheet", !!dialog);
			const title = dialog?.querySelector<HTMLElement>(".session-sheet-title") ?? null;
			if (title === heading) return;
			titleObserver?.disconnect();
			heading = title;
			const spacer = dialog?.querySelector<HTMLElement>(".session-sheet-spacer");
			if (!title || !spacer || !dialog) return;
			spacer.dataset.title = title.innerText;
			titleObserver = new IntersectionObserver(([entry]) => {
				spacer.toggleAttribute("data-compact", !entry.isIntersecting);
			}, { root: dialog, rootMargin: "-60px 0px 0px" });
			titleObserver.observe(title);
		};
		new MutationObserver(sheet).observe(doc.body, { subtree: true, attributes: true, attributeFilter: ["open"], childList: true });
		sheet();
		doc.documentElement.classList.add("hero-idle");
		win.addEventListener("pointerdown", (e) => touch.press(e.clientX / 201 - 1, e.clientY / 437 - 1), { passive: true });
		for (const type of ["pointerup", "pointercancel"]) win.addEventListener(type, () => touch.release(), { passive: true });
		for (const type of ["touchstart", "pointerdown", "keydown"]) win.addEventListener(type, () => doc!.documentElement.classList.remove("hero-idle"), { once: true, passive: true });
		for (const type of ["wheel", "touchstart", "pointerdown", "keydown"]) win.addEventListener(type, (event) => {
			if (event.isTrusted) {
				userAt = performance.now();
				cancelSwipe();
			}
		}, { passive: true });
		// Show it once the app has drawn something.
		const ready = () => doc!.querySelector(".mobile-app-tabs, main, .session-exercises");
		const reveal = () => {
			if (ready()) {
				el.classList.add("is-loaded");
				show(step);
				// Replace the poster once the first screen has real content (and its sheet, if any).
				let waited = 0;
				const settle = () => {
					const sheet = !webSteps[step].sheet || doc!.querySelector("dialog[open]");
					if ((sheet && doc!.body.scrollHeight > 600) || (waited += 150) > 6000) setTimeout(markReady, 500);
					else setTimeout(settle, 150);
				};
				settle();
			} else setTimeout(reveal, 120);
		};
		reveal();
	});

	el.addEventListener("pointerenter", () => (userAt = performance.now() + 60_000));
	el.addEventListener("pointerleave", () => (userAt = performance.now()));

	let timers: number[] = [];
	const find = (sel: string, text?: string) =>
		Array.from(doc?.querySelectorAll<HTMLElement>(sel) ?? []).find((n) => n.getClientRects().length > 0 && (!text || n.textContent?.trim() === text)) ?? null;
	/** Show a finger tapping the middle of `target`; false when it is off screen. */
	const touchOn = (target: HTMLElement, hold: number) => {
		const r = target.getBoundingClientRect();
		const x = r.left + r.width / 2;
		const y = r.top + r.height / 2;
		if (x < 0 || x > 402 || y < 0 || y > 874) return false;
		finger.down(x, y);
		timers.push(window.setTimeout(() => finger.up(true), hold));
		return true;
	};
	/** Once the target is on screen and still, the finger lands and presses; the click lands as it lifts. */
	const press = (i: number, target: HTMLElement, tries = 20, lastY = Number.NaN) => {
		if (step !== i) return;
		const r = target.getBoundingClientRect();
		const moving = r.bottom < 0 || r.top > 874 || !(Math.abs(r.top - lastY) <= 0.5);
		if (moving && tries > 0) timers.push(window.setTimeout(() => press(i, target, tries - 1, r.top), 50));
		else if (!touchOn(target, 200)) target.click();
		else timers.push(window.setTimeout(() => step === i && target.click(), 200));
	};
	/** Click once it exists, while this step is still showing. */
	const tap = (i: number, sel: string, text?: string, tries = 30) => {
		if (step !== i) return;
		const target = find(sel, text);
		if (target) press(i, target);
		else if (tries > 0) timers.push(window.setTimeout(() => tap(i, sel, text, tries - 1), 100));
	};
	let cancelSwipe = () => {};
	const swipe = (target: HTMLElement, distance: number) => {
		const bounds = target.getBoundingClientRect();
		const x = bounds.left + bounds.width / 2;
		const y = bounds.top + bounds.height / 2;
		const pointer = (type: string, dx: number) => target.dispatchEvent(new PointerEvent(type, {
			bubbles: true, pointerId: 1, pointerType: "touch", isPrimary: true,
			buttons: type === "pointerup" || type === "pointercancel" ? 0 : 1,
			clientX: x + dx, clientY: y,
		}));
		const started = performance.now();
		let frameId: number;
		let moved = 0;
		pointer("pointerdown", 0);
		touch.press(x / 201 - 1, y / 437 - 1);
		finger.down(x, y);
		const finish = (type: "pointerup" | "pointercancel") => {
			cancelAnimationFrame(frameId);
			pointer(type, moved);
			touch.release();
			finger.up();
			cancelSwipe = () => {};
		};
		const move = (now: number) => {
			const elapsed = now - started;
			if (elapsed >= 380) {
				const t = Math.min(1, (elapsed - 380) / 640);
				moved = distance * t * t * (3 - 2 * t);
				pointer("pointermove", moved);
				touch.press((x + moved) / 201 - 1, y / 437 - 1);
				finger.move(x + moved, y);
			}
			if (elapsed < 1280) frameId = requestAnimationFrame(move);
			else finish("pointerup");
		};
		cancelSwipe = () => finish("pointercancel");
		frameId = requestAnimationFrame(move);
	};

	function show(i: number) {
		// Stop an in-flight Start sweep before it can navigate over the new step.
		if (doc) win?.dispatchEvent(new Event("sgym:demo-step"));
		cancelSwipe();
		const previous = step;
		step = i;
		// Each time round the walkthrough starts from the same workout, so Log and Adjust have a set to act on.
		if (i === 0 && previous !== 0) win?.dispatchEvent(new Event("sgym:demo-reset"));
		timers.forEach(clearTimeout);
		timers = [];
		finger.up();
		dragging = false;
		if (!win || !doc) return;
		const s = webSteps[i];
		const sheetOpen = !!doc.querySelector("dialog[open]");
		const close = !s.sheet && sheetOpen ? find(".session-sheet-close") : null;
		if (close) {
			touchOn(close, 180);
			close.click();
		}
		const want = s.path;
		if (win.location.pathname !== want) {
			win.history.pushState(null, "", want);
			win.dispatchEvent(new PopStateEvent("popstate"));
		}
		// Keep the current offset until the next view has laid out, then glide to its anchor.
		const behavior = win.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth";
		from = to = 0;
		if (!s.sheet) {
			win.requestAnimationFrame(() => win?.requestAnimationFrame(() => {
				if (step !== i || !win) return;
				from = top();
				to = from + s.drift;
				win.scrollTo({ top: from, behavior });
			}));
		}
		// The exercise sheet: open it (once), scroll it, then the step's taps.
		const later = (ms: number, f: () => void) => timers.push(window.setTimeout(() => step === i && f(), ms));
		const you = s.sheet && sheetOpen ? find('dialog[open] [data-workout-side="you"][aria-pressed="false"]') : null;
		if (you) {
			touchOn(you, 180);
			you.click();
		}
		if (s.sheet && (!sheetOpen || s.sheetAnchor || webSteps[previous].sheetAnchor)) {
			if (!sheetOpen) later(150, () => tap(i, ".session-exercise-button"));
			const anchor = s.sheetAnchor;
			later(sheetOpen ? 100 : 700, () => {
				// Aligning the close button to the top scrolls away the sheet's header padding.
				if (anchor) {
					// Scroll the sheet alone so the chart stays on the most recent lift.
					const dialog = find("dialog[open]");
					const chart = find(`dialog[open] ${anchor}`);
					if (dialog && chart) {
						const offset = chart.getBoundingClientRect().top - dialog.getBoundingClientRect().top;
						dialog.scrollTo({ top: dialog.scrollTop + offset - (dialog.clientHeight - chart.offsetHeight) / 2, behavior });
					}
				} else find("dialog[open]")?.scrollTo({ top: 0, behavior });
			});
		}
		for (const a of s.actions) {
			later(a.at, () => {
				if ("click" in a) tap(i, a.click, a.text);
				else {
					const target = find(a.swipe);
					if (target) swipe(target, a.distance);
					else {
						find('[aria-label="Suggested next set: 1 reps at 270 pounds"] [aria-label="Log suggested set"]')?.click();
						later(150, () => {
							const logged = find(a.swipe);
							if (logged) swipe(logged, a.distance);
						});
					}
				}
			});
		}
	}

	return {
		el,
		show,
		ready,
		/** Someone is using the app: hold the current screen. */
		busy: () => performance.now() - userAt < 2500,
		/** Scroll the screen slowly through its step, k from 0 to 1. */
		drift(k: number) {
			if (!win || to <= from || performance.now() - userAt < 2500) {
				if (dragging) finger.up();
				dragging = false;
				return;
			}
			const e = k < 0.15 ? 0 : (k - 0.15) / 0.85;
			const y = from + (to - from) * (1 - Math.cos(Math.PI * Math.min(1, e))) / 2;
			// A slow drag up the screen carries the page with it.
			const fy = 660 - (y - from);
			if (e > 0 && e < 1) {
				if (!dragging) finger.down(296, fy);
				else finger.move(296, fy);
				dragging = true;
			} else if (dragging) {
				finger.up();
				dragging = false;
			}
			if (Math.abs(win.scrollY - y) > 0.5) win.scrollTo(0, y);
		},
	};
}
