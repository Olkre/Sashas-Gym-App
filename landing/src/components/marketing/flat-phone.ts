import { createWebScreen } from "./phone-hero-web";
import { WEB_DWELL } from "./phone-hero-timeline";

export function mountFlatPhone(root: HTMLElement) {
	const stage = root.querySelector<HTMLElement>("[data-phone-stage]")!;
	const steps = [...root.querySelectorAll<HTMLButtonElement>("[data-hero-step]")];
	const titles = [...root.querySelectorAll<HTMLElement>("[data-hero-title]")];
	const screen = createWebScreen({ press() {}, release() {} });
	const surface = stage.querySelector<HTMLElement>(".flat-phone")!;
	surface.append(screen.el);
	root.classList.add("is-scripted");

	function layout() {
		const scale = Math.min((stage.clientWidth - 16) / surface.offsetWidth, (stage.clientHeight - 24) / surface.offsetHeight, 1.12);
		surface.style.transform = `scale(${scale})`;
	}
	layout();
	const observer = new ResizeObserver(layout);
	observer.observe(stage);
	observer.observe(surface);

	let paused = matchMedia("(prefers-reduced-motion: reduce)").matches;
	let current = 0;
	let elapsed = 0;
	let last = 0;
	let frame = 0;
	let ready = false;
	let visible = false;
	function select(index: number) {
		if (index !== current) screen.show(index);
		current = index;
		elapsed = 0;
		steps.forEach((button, i) => {
			button.setAttribute("aria-current", i === index ? "step" : "false");
			button.toggleAttribute("data-done", i < index);
			button.style.setProperty("--p", "0");
			titles[i].toggleAttribute("data-current", i === index);
			titles[i].style.removeProperty("visibility");
		});
	}
	function tick(now: number) {
		if (!screen.busy()) {
			elapsed += Math.max(0, now - last) / 1000;
			if (elapsed >= WEB_DWELL) select((current + 1) % steps.length);
			const progress = elapsed / WEB_DWELL;
			screen.drift(progress);
			steps[current].style.setProperty("--p", String(progress));
		}
		last = now;
		frame = requestAnimationFrame(tick);
	}
	function playback() {
		cancelAnimationFrame(frame);
		last = performance.now();
		if (ready && visible && !paused && !document.hidden) frame = requestAnimationFrame(tick);
	}
	root.addEventListener("hero-pause", (event) => {
		paused = (event as CustomEvent<boolean>).detail;
		playback();
	});
	steps.forEach((button, index) => button.onclick = () => select(index));
	select(0);
	new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; playback(); }).observe(stage);
	document.addEventListener("visibilitychange", playback);
	// The still and the dashboard share the same frame. Finish the
	// entrance even when a warm iframe is ready before the phone settles.
	const entrance = stage.getAnimations().map(animation => animation.finished);
	Promise.allSettled([screen.ready, ...entrance]).then(() => {
		ready = true;
		root.classList.add("is-ready");
		playback();
	});
}
