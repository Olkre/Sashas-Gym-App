// A finger on the demo phone, like the touch circles in an iOS screen recording: it lands,
// presses, follows a drag, and lifts with a ripple. Coordinates are the screen's 402 × 874 points.

const SIZE = 44;
const EASE = "cubic-bezier(.2,.8,.2,1)";

export function createTouchIndicator(parent: HTMLElement) {
	const layer = document.createElement("div");
	layer.setAttribute("aria-hidden", "true");
	Object.assign(layer.style, { position: "absolute", inset: "0", zIndex: "40", pointerEvents: "none", overflow: "hidden", borderRadius: "inherit" });
	const dot = document.createElement("div");
	Object.assign(dot.style, {
		position: "absolute",
		left: `${-SIZE / 2}px`,
		top: `${-SIZE / 2}px`,
		width: `${SIZE}px`,
		height: `${SIZE}px`,
		borderRadius: "50%",
		background: "radial-gradient(circle, rgb(160 160 168 / .62), rgb(112 112 122 / .58) 72%)",
		boxShadow: "inset 0 0 0 1.5px rgb(255 255 255 / .85), 0 0 0 1px rgb(0 0 0 / .16), 0 4px 14px rgb(0 0 0 / .24)",
		opacity: "0",
		willChange: "transform, opacity",
	});
	layer.append(dot);
	parent.append(layer);

	let x = 0;
	let y = 0;
	let isDown = false;
	const place = (nx: number, ny: number) => {
		x = nx;
		y = ny;
		dot.style.translate = `${x}px ${y}px`;
	};
	const ripple = () => {
		const ring = document.createElement("div");
		Object.assign(ring.style, {
			position: "absolute",
			left: `${-SIZE / 2}px`,
			top: `${-SIZE / 2}px`,
			width: `${SIZE}px`,
			height: `${SIZE}px`,
			borderRadius: "50%",
			border: "2px solid rgb(255 255 255 / .9)",
			boxShadow: "0 0 0 1px rgb(0 0 0 / .16), inset 0 0 0 1px rgb(0 0 0 / .16)",
			translate: `${x}px ${y}px`,
		});
		layer.append(ring);
		ring.animate([{ transform: "scale(.9)", opacity: 0.9 }, { transform: "scale(1.9)", opacity: 0 }], { duration: 480, easing: "cubic-bezier(.1,.6,.3,1)" }).finished.then(() => ring.remove(), () => ring.remove());
	};

	const api = {
		/** The finger lands at (x, y). */
		down(nx: number, ny: number) {
			place(nx, ny);
			isDown = true;
			dot.getAnimations().forEach((a) => a.cancel());
			dot.animate([{ opacity: 0, transform: "scale(1.35)" }, { opacity: 1, transform: "scale(.88)" }], { duration: 170, easing: EASE, fill: "forwards" });
		},
		move(nx: number, ny: number) {
			if (isDown) place(nx, ny);
		},
		/** The finger lifts; a tap leaves a ripple. */
		up(withRipple = false) {
			if (!isDown) return;
			isDown = false;
			if (withRipple) ripple();
			dot.getAnimations().forEach((a) => a.cancel());
			dot.animate([{ opacity: 1, transform: "scale(.88)" }, { opacity: 0, transform: "scale(1.12)" }], { duration: 260, easing: "ease-out", fill: "forwards" });
		},
		/** Hide at once, without a lift. */
		clear() {
			isDown = false;
			dot.getAnimations().forEach((a) => a.cancel());
			dot.style.opacity = "0";
		},
		get active() {
			return isDown;
		},
	};
	return api;
}
