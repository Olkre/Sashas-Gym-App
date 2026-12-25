// Live 3D phone for the hero. A port of the App Store header video renderer
// (tools/appstore-video/main.js) that runs in real time: the same model, light,
// lifted controls and loop, with screen clips played as video.
import * as THREE from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { DRACOLoader } from "three/examples/jsm/loaders/DRACOLoader.js";
import { RectAreaLightUniformsLib } from "three/examples/jsm/lights/RectAreaLightUniformsLib.js";
import { ENTRY, T, WEB_DWELL, frame, io, out, stepAt, stepTargets, titles, webSteps, type Lift, type ShotId } from "./phone-hero-timeline";
import { createWebScreen } from "./phone-hero-web";

const rad = Math.PI / 180;
/** Screen canvas: 402 × 874 pt at 2 px a point, the size of the clips. */
const PT = 2;
const CW = 402 * PT;
const CH = 874 * PT;
const PHONE_UNITS = 6.3;
/** Poster size in px. Its height maps to the stage height, so it lines up when shown at height: 100%. */
const POSTER = [1000, 1400] as const;

export async function mountPhoneHero(root: HTMLElement) {
	const stage = root.querySelector<HTMLElement>("[data-phone-stage]")!;
	const titleEls = [...root.querySelectorAll<HTMLElement>("[data-hero-title]")];
	const live = root.querySelector<HTMLElement>("[data-hero-live]");
	const steps = [...root.querySelectorAll<HTMLButtonElement>("[data-hero-step]")];
	const fills = steps.map((b) => b.querySelector<HTMLElement>("[data-step-fill]"));
	const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
	// "web": the live web app runs on the screen instead of the recorded clips.
	const web = root.dataset.variant === "web";
	// Presses on the app tip the phone too (see `press` below).
	const touch = { press: (_x: number, _y: number) => {}, release: () => {} };
	const webScreen = web ? createWebScreen({ press: (x, y) => touch.press(x, y), release: () => touch.release() }) : null;

	const words = titleEls.map((el) => [...el.querySelectorAll<HTMLElement>("[data-word]")]);

	// Poster mode (dev only): a still of the first frame for public/hero/poster.webp.
	const poster = import.meta.env.DEV && new URLSearchParams(location.search).has("poster");

	// The model loads while the clips do; only the first clip has to be ready to start.
	const draco = new DRACOLoader().setDecoderPath("/draco/");
	const modelReady = new GLTFLoader().setDRACOLoader(draco).loadAsync("/models/iphone.glb");

	// Screen clips. They play in real time and are nudged back in step with the loop.
	const ids: ShotId[] = web ? [] : ["log", "sl", "pr2", "map"];
	const videos = {} as Record<ShotId, HTMLVideoElement>;
	const early = (window as unknown as { __heroClips?: HTMLVideoElement[] }).__heroClips;
	const clipReady = ids.map(
		(id, i) =>
			new Promise<void>((ok) => {
				let v = early?.[i];
				if (!v) {
					v = document.createElement("video");
					v.muted = true;
					v.defaultMuted = true;
					v.playsInline = true;
					v.setAttribute("playsinline", "");
					v.setAttribute("muted", "");
					v.preload = i ? "metadata" : "auto";
					v.crossOrigin = "anonymous";
					v.src = `/hero/${id}.mp4`;
					v.load();
				}
				videos[id] = v;
				if (v.readyState >= 2) return ok();
				const done = () => ok();
				v.addEventListener("loadeddata", done, { once: true });
				v.addEventListener("error", done, { once: true });
			}),
	);
	if (!web) await clipReady[0];

	const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, powerPreference: "high-performance" });
	renderer.setClearColor(0, 0);
	renderer.domElement.className = "phone-hero-canvas";
	renderer.domElement.setAttribute("aria-hidden", "true");
	stage.append(renderer.domElement);

	RectAreaLightUniformsLib.init();
	const scene = new THREE.Scene();
	scene.environment = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), 0.04).texture;
	scene.environmentIntensity = 0.35;
	scene.add(new THREE.HemisphereLight("#ffffff", "#9c9caa", 3.2));
	const rect = (color: string, power: number, az: number, el: number, size: number) => {
		const l = new THREE.RectAreaLight(color, power, size, size);
		const a = az * rad;
		const e = el * rad;
		l.position.set(Math.sin(a) * Math.cos(e) * 10, Math.sin(e) * 10, Math.cos(a) * Math.cos(e) * 10);
		l.lookAt(0, 0, 0);
		scene.add(l);
	};
	rect("#e9f0ff", 3, 70, 10, 6);
	rect("#e9f0ff", 3, -70, 10, 6);
	rect("#ffffff", 6, 150, 25, 4);
	rect("#ffffff", 6, -150, 25, 4);
	rect("#ffffff", 4, -20, 60, 6);

	const cv = document.createElement("canvas");
	cv.width = CW;
	cv.height = CH;
	const g = cv.getContext("2d")!;
	const base = document.createElement("canvas");
	base.width = CW;
	base.height = CH;
	const bg = base.getContext("2d")!;
	const mk = (c: HTMLCanvasElement) => {
		const t = new THREE.CanvasTexture(c);
		t.colorSpace = THREE.SRGBColorSpace;
		t.anisotropy = renderer.capabilities.getMaxAnisotropy();
		return t;
	};
	const tex = mk(cv);
	const btex = mk(base);

	function island() {
		g.fillStyle = "#000";
		g.beginPath();
		g.roundRect(138.5 * PT, 14 * PT, 125 * PT, 37 * PT, 18.5 * PT);
		g.fill();
		g.strokeStyle = "rgba(255,255,255,.17)";
		g.lineWidth = 2;
		g.stroke();
		const l = g.createRadialGradient(243 * PT, 31.5 * PT, 2, 244 * PT, 32.5 * PT, 7 * PT);
		l.addColorStop(0, "#2b3a66");
		l.addColorStop(0.35, "#131a30");
		l.addColorStop(0.8, "#07090f");
		l.addColorStop(1, "#000");
		g.fillStyle = l;
		g.beginPath();
		g.arc(244 * PT, 32.5 * PT, 6.2 * PT, 0, 7);
		g.fill();
	}

	const rr = (w: number, h: number, r: number) => {
		const s = new THREE.Shape();
		const x = -w / 2;
		const y = -h / 2;
		s.moveTo(x + r, y);
		s.lineTo(x + w - r, y);
		s.absarc(x + w - r, y + r, r, -Math.PI / 2, 0, false);
		s.lineTo(x + w, y + h - r);
		s.absarc(x + w - r, y + h - r, r, 0, Math.PI / 2, false);
		s.lineTo(x + r, y + h);
		s.absarc(x + r, y + h - r, r, Math.PI / 2, Math.PI, false);
		s.lineTo(x, y + r);
		s.absarc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
		return new THREE.ShapeGeometry(s, 48);
	};
	const uvs = (geo: THREE.BufferGeometry, fn: (x: number, y: number) => [number, number]) => {
		const pos = geo.attributes.position;
		const uv = geo.attributes.uv;
		for (let i = 0; i < pos.count; i++) uv.setXY(i, ...fn(pos.getX(i), pos.getY(i)));
		return geo;
	};
	function soft(color: string, w: number, h: number, r: number, blur: number) {
		const S = 90;
		const e = document.createElement("canvas");
		e.width = (w + blur * 4) * S;
		e.height = (h + blur * 4) * S;
		const x = e.getContext("2d")!;
		x.filter = `blur(${blur * S}px)`;
		x.fillStyle = color;
		x.beginPath();
		x.roundRect(blur * 2 * S, blur * 2 * S, w * S, h * S, r * S);
		x.fill();
		return new THREE.Mesh(
			new THREE.PlaneGeometry(w + blur * 4, h + blur * 4),
			new THREE.MeshBasicMaterial({ map: mk(e), transparent: true, depthWrite: false, toneMapped: false }),
		);
	}

	const grp = new THREE.Group();
	scene.add(grp);
	const model = (await modelReady).scene;
	draco.dispose();
	model.rotation.y = Math.PI;
	{
		const b = new THREE.Box3().setFromObject(model);
		const s = b.getSize(new THREE.Vector3());
		const c = b.getCenter(new THREE.Vector3());
		const k = PHONE_UNITS / s.y;
		model.scale.multiplyScalar(k);
		model.position.copy(c.multiplyScalar(-k));
		grp.add(model);
		grp.updateMatrixWorld(true);
	}
	let D = { w: 0, h: 0, x: 0, y: 0, z: 0 };
	model.traverse((o) => {
		const m = o as THREE.Mesh;
		if (!m.isMesh) return;
		const mat = m.material as THREE.MeshStandardMaterial;
		if (mat.name === "PaletteMaterial004") m.visible = false; // no logo on the back
		if (["dxCVrUCvYhjVxqy", "eShKpuMNVJTRrgg"].includes(mat.name)) {
			mat.color.set("#292a2d");
			mat.map = null;
			mat.metalness = 0.75;
			mat.roughness = 0.5;
			mat.roughnessMap = null;
		}
		if (mat.name === "pIJKfZsazmcpEiU") {
			const x = new THREE.Box3().setFromObject(m);
			const s = x.getSize(new THREE.Vector3());
			const c = x.getCenter(new THREE.Vector3());
			// The model's black border is about twice a real iPhone's, which makes the screen look
			// sunk into the phone; grow the display over part of it.
			D = { w: s.x + 0.07, h: s.y + 0.07, x: c.x, y: c.y, z: x.max.z };
			m.visible = false;
		}
	});
	const u = D.w / 402;
	const v = D.h / 874;
	const disp = new THREE.Mesh(
		uvs(rr(D.w, D.h, 0.36), (x, y) => [x / D.w + 0.5, y / D.h + 0.5]),
		new THREE.MeshBasicMaterial({ map: btex, toneMapped: false }),
	);
	disp.position.set(D.x, D.y, D.z + 0.002);
	grp.add(disp);

	// The web app sits on the screen, one CSS px to a point. The camera is orthographic, so the
	// screen projects to a flat 2D transform: Safari misplaces and fails to clip iframes inside
	// CSS 3D transforms, so this avoids them.
	let layer: HTMLDivElement | null = null;
	const anchor = new THREE.Object3D();
	if (webScreen) {
		disp.material.map = null;
		disp.material.color.set("#000");
		layer = document.createElement("div");
		layer.className = "phone-web-layer";
		layer.append(webScreen.el);
		stage.append(layer);
		Object.assign(webScreen.el.style, { position: "absolute", left: "0", top: "0", transformOrigin: "0 0" });
		anchor.position.set(D.x, D.y, D.z + 0.003);
		anchor.scale.set(u, v, 1);
		grp.add(anchor);
	}
	const corner = new THREE.Vector3();
	/** Screen position in stage px of the point (px, py) of the 402 × 874 web screen. */
	const project = (px: number, py: number) => {
		corner.set(px - 201, 437 - py, 0).applyMatrix4(anchor.matrixWorld).project(cam);
		return [((corner.x + 1) / 2) * W, ((1 - corner.y) / 2) * H] as const;
	};
	const placeWeb = () => {
		if (!webScreen) return;
		const [ox, oy] = project(0, 0);
		const [rx, ry] = project(402, 0);
		const [bx, by] = project(0, 874);
		const a = (rx - ox) / 402, b = (ry - oy) / 402, c = (bx - ox) / 874, d = (by - oy) / 874;
		// Facing away: hide it rather than show it mirrored.
		webScreen.el.style.visibility = a * d - b * c > 0 ? "" : "hidden";
		webScreen.el.style.transform = `matrix(${a},${b},${c},${d},${ox},${oy})`;
		// The glass's sheen slides across as the phone turns, so the screen reads as under glass.
		webScreen.el.style.setProperty("--sheen", `${(50 + (grp.rotation.y / rad) * 2.2).toFixed(1)}%`);
	};

	type LiftParts = {
		p: THREE.Group;
		sh: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
		gl: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
		edge: THREE.Mesh<THREE.ShapeGeometry, THREE.MeshBasicMaterial>;
		home: [number, number];
	};
	const lifts: Record<string, LiftParts> = {};
	function lift(id: string, l: Lift): LiftParts {
		const [x, y, w, h] = l.r;
		const gw = w * u;
		const gh = h * v;
		const gr = Math.min(l.rad * u, gh / 2 - 0.001);
		const p = new THREE.Group();
		const sh = soft("#000", gw, gh, gr, 0.16);
		const gl = soft(l.glow, gw, gh, gr, 0.12);
		gl.position.z = -0.03;
		sh.renderOrder = 1;
		gl.renderOrder = 2;
		const edge = new THREE.Mesh(
			rr(gw + 0.02, gh + 0.02, gr + 0.01),
			new THREE.MeshBasicMaterial({ color: new THREE.Color("#fff").lerp(new THREE.Color(l.glow), 0.5), transparent: true, toneMapped: false }),
		);
		edge.position.z = -0.004;
		edge.renderOrder = 3;
		const face = new THREE.Mesh(
			uvs(rr(gw, gh, gr), (px, py) => [(x + (px / gw + 0.5) * w) / 402, 1 - (y + (0.5 - py / gh) * h) / 874]),
			new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, transparent: true }),
		);
		face.renderOrder = 4;
		p.add(sh, gl, edge, face);
		grp.add(p);
		return (lifts[id] = { p, sh, gl, edge, home: [D.x + (x + w / 2 - 201) * u, D.y + (437 - y - h / 2) * v] });
	}

	const cam = new THREE.OrthographicCamera();
	cam.position.z = 40;

	// Size: the phone fills the stage height.
	let needsRender = true;
	let W = 0;
	let H = 0;
	let density = 1;
	const resize = () => {
		const width = poster ? POSTER[0] : Math.max(1, stage.clientWidth);
		const height = poster ? POSTER[1] : Math.max(1, stage.clientHeight);
		// Page zoom changes devicePixelRatio, pinch zoom changes visualViewport.scale.
		// Bound the antialiased framebuffer even when zooming a large desktop stage.
		const scale = devicePixelRatio * (window.visualViewport?.scale ?? 1);
		const ratio = poster ? 1 : web
			? Math.min(Math.max(1.5, scale), Math.sqrt(5_000_000 / (width * height)), 4096 / Math.max(width, height))
			: Math.min(2, devicePixelRatio);
		if (width === W && height === H && density === ratio) return;
		W = width;
		H = height;
		density = ratio;
		needsRender = true;
	};
	resize();

	// Drag to turn the phone; it springs back to the loop when let go.
	const drag = { on: false, x0: 0, y0: 0, yaw: 0, pitch: 0, vy: 0, vp: 0 };
	// No swing-in: the canvas takes over from a poster of the same pose.
	const entry = { from: 0, start: 0, ms: 2100 };
	const pointer = { x: 0, y: 0, tx: 0, ty: 0 };
	// Pressing the phone pushes it: the pressed spot tips away, then springs back on release.
	const press = { tx: 0, ty: 0, x: 0, y: 0 };
	const pressAt = (nx: number, ny: number) => {
		press.tx = Math.max(-1, Math.min(1, nx));
		press.ty = Math.max(-1, Math.min(1, ny));
	};
	const unpress = () => {
		press.tx = press.ty = 0;
	};
	touch.press = pressAt;
	touch.release = unpress;
	stage.addEventListener("pointerdown", (e) => {
		const r = stage.getBoundingClientRect();
		const [cx, cy] = project(201, 437);
		const [lx] = project(0, 437);
		const [, ty] = project(201, 0);
		pressAt((e.clientX - r.left - cx) / Math.max(1, cx - lx), (e.clientY - r.top - cy) / Math.max(1, cy - ty));
		drag.on = true;
		drag.x0 = e.clientX - drag.yaw / 0.45;
		drag.y0 = e.clientY - drag.pitch / 0.25;
		stage.setPointerCapture(e.pointerId);
		stage.classList.add("is-dragging");
	});
	stage.addEventListener("pointermove", (e) => {
		if (!drag.on) return;
		drag.yaw = (e.clientX - drag.x0) * 0.45;
		drag.pitch = Math.max(-25, Math.min(25, (e.clientY - drag.y0) * 0.25));
	});
	const release = () => {
		unpress();
		drag.on = false;
		stage.classList.remove("is-dragging");
		// Settle on the nearest whole turn, so a full spin keeps going.
		drag.yaw -= Math.round(drag.yaw / 360) * 360;
	};
	stage.addEventListener("pointerup", release);
	stage.addEventListener("pointercancel", release);
	addEventListener(
		"pointermove",
		(e) => {
			if (e.pointerType !== "mouse") return;
			pointer.tx = (e.clientX / innerWidth) * 2 - 1;
			pointer.ty = (e.clientY / innerHeight) * 2 - 1;
		},
		{ passive: true },
	);

	// Keep each clip in step with the loop without seeking every frame.
	function sync(id: ShotId, want: number | null, playing: boolean) {
		const vid = videos[id];
		if (!vid.duration) return;
		const end = vid.duration - 0.05;
		const target = Math.min(end, want ?? 0);
		const hold = !playing || want === null || want <= 0 || want >= end;
		if (hold) {
			if (!vid.paused) vid.pause();
			if (Math.abs(vid.currentTime - target) > 0.04) vid.currentTime = target;
		} else {
			if (Math.abs(vid.currentTime - target) > 0.18) vid.currentTime = target;
			if (vid.paused) vid.play().catch(() => {});
		}
	}

	let t = reduce ? 0.2 : ENTRY;
	if (poster) {
		pointer.tx = pointer.ty = 0;
	}
	let last = performance.now();
	let visible = true;
	let running = !reduce && !poster;
	let beat = -1;
	let step = -1;
	// A jump to a step: the phone makes one quick turn and the screen changes while its back is turned.
	const jump = { start: 0, target: 0, swapped: true, swapAt: 0, ms: 1050 };
	// The live app animates its own routes and sheets. Keep the phone steady.
	let webStep = 0;
	let elapsed = 0;
	const showWebStep = (i: number) => {
		webStep = i;
		elapsed = 0;
		webScreen!.show(i);
	};

	function draw(now: number) {
		const dt = Math.max(0, (now - last) / 1000);
		last = now;
		if (running && !web) t = (t + Math.min(0.05, dt)) % T;
		const jk = jump.start ? Math.max(0, Math.min(1, (now - jump.start) / jump.ms)) : 1;
		if (!jump.swapped && jk >= 0.5) {
			t = jump.target;
			jump.swapped = true;
			jump.swapAt = now;
		}
		if (jk >= 1) jump.start = 0;
		const jumpYaw = jk >= 1 ? 0 : -360 * io(jk);
		if (webScreen && running && root.classList.contains("is-ready") && !webScreen.busy()) {
			elapsed += dt;
			if (elapsed >= WEB_DWELL) showWebStep((webStep + 1) % webSteps.length);
			webScreen.drift(elapsed / WEB_DWELL);
		}
		const s = frame(t);

		if (!web) {
		const shown = new Set(s.screens.map(([id]) => id));
		for (const id of ids) {
			const sc = s.screens.find(([sid]) => sid === id);
			sync(id, sc ? sc[1] : 0, running && shown.has(id));
		}

		s.screens.forEach(([id, , a], k) => {
			g.globalAlpha = k ? a : 1;
			if (videos[id].readyState >= 2) g.drawImage(videos[id], 0, 0, CW, CH);
		});
		g.globalAlpha = 1;
		if (s.dim) {
			g.fillStyle = `rgba(0,0,0,${0.45 * s.dim})`;
			g.fillRect(0, 0, CW, 58 * PT);
		}
		island();
		bg.drawImage(cv, 0, 0);

		for (const [id, l] of Object.entries(s.lifts) as [string, Lift][]) {
			const o = lifts[id] ?? lift(id, l);
			const k = l.k;
			o.p.visible = k > 0.002;
			if (!o.p.visible) continue;
			const [x, y, w, h] = l.r;
			bg.globalAlpha = Math.min(1, k * 4);
			bg.fillStyle = l.hole;
			bg.beginPath();
			bg.roundRect((x - 1) * PT, (y - 1) * PT, (w + 2) * PT, (h + 2) * PT, l.rad * PT);
			bg.fill();
			bg.globalAlpha = 1;
			o.p.position.set(o.home[0] + l.dx * k, o.home[1], D.z + 0.004 + l.z * k);
			o.p.scale.setScalar(1 + (l.s - 1) * k - (l.press ?? 0) * 0.05);
			o.sh.position.set(0, -0.1 * k, -l.z * k * 0.5);
			o.sh.material.opacity = 0.75 * k;
			o.gl.material.opacity = 0.5 * k;
			o.edge.material.opacity = 0.6 * k;
		}
		for (const id in lifts) if (!(id in s.lifts)) lifts[id].p.visible = false;

		if (s.touch.a > 0) {
			for (const c of [g, bg]) {
				c.fillStyle = `rgba(255,255,255,${0.42 * s.touch.a})`;
				c.strokeStyle = `rgba(255,255,255,${0.7 * s.touch.a})`;
				c.lineWidth = 3;
				c.beginPath();
				c.arc(s.touch.x * PT, s.touch.y * PT, s.touch.r * PT, 0, 7);
				c.fill();
				c.stroke();
			}
		}
		tex.needsUpdate = true;
		btex.needsUpdate = true;
		}

		// The press: ease toward the pressed tilt and back, rotation only (no size change).
		press.x += (press.tx - press.x) * 0.12;
		press.y += (press.ty - press.y) * 0.12;
		// Pointer parallax and the drag spring.
		pointer.x += (pointer.tx - pointer.x) * 0.06;
		pointer.y += (pointer.ty - pointer.y) * 0.06;
		if (!drag.on) {
			drag.vy = (drag.vy + -drag.yaw * 0.06) * 0.78;
			drag.vp = (drag.vp + -drag.pitch * 0.06) * 0.78;
			drag.yaw += drag.vy;
			drag.pitch += drag.vp;
		}
		if (!entry.start) entry.start = now;
		const ek = Math.min(1, (now - entry.start) / entry.ms);
		const entryYaw = entry.from * (1 - out(ek));
		// Room for the step switcher under the phone.
		const k = H / (PHONE_UNITS * 1.24);
		const raise = 0.34;
		Object.assign(cam, { left: -W / 2 / k, right: W / 2 / k, top: H / 2 / k - raise, bottom: -H / 2 / k - raise, near: 0.1, far: 100 });
		cam.updateProjectionMatrix();
		const pitch = (-8 + pointer.y * 4 + drag.pitch + press.y * 3) * rad;
		const yaw = ((web ? -22 : s.yaw) + pointer.x * 7 + press.x * 4 + drag.yaw + entryYaw + jumpYaw) * rad;
		// The iframe composites independently. Don't redraw the 3D shell for subpixel changes.
		if (!web || needsRender || Math.abs(grp.rotation.x - pitch) > 0.0001 || Math.abs(grp.rotation.y - yaw) > 0.0001) {
			// Resizing clears the canvas. Only do it when we can redraw in the same frame.
			if (needsRender) renderer.setDrawingBufferSize(W, H, density);
			grp.rotation.set(pitch, yaw, 0, "XYZ");
			grp.position.y = 0;
			renderer.render(scene, cam);
			placeWeb();
			needsRender = false;
		}
		if (poster) (window as unknown as { __poster?: string }).__poster = renderer.domElement.toDataURL("image/png");

		// Words of each title. A jump fades the old title out and blurs the new one in.
		const fadeOut = !jump.swapped ? out(Math.min(1, jk * 2.2)) : 0;
		const sinceSwap = jump.swapAt ? (now - jump.swapAt) / 1000 : 9;
		if (sinceSwap > 1.5) jump.swapAt = 0;
		const [cur, prog] = web ? [webStep, elapsed / WEB_DWELL] : stepAt(t);
		if (!web) words.forEach((ws, i) => {
			ws.forEach((w, n) => {
				let [o, b, sc] = reduce ? [i === cur ? 1 : 0, 0, 1] : titles[i].word(t, n);
				if (!reduce && fadeOut > 0) {
					o *= 1 - fadeOut;
					b += 14 * fadeOut;
				} else if (!reduce && sinceSwap < 1.5) {
					const a = out(Math.min(1, Math.max(0, (sinceSwap - n * 0.08) / 0.45)));
					o *= a;
					b += 18 * (1 - a);
					sc *= 0.94 + 0.06 * a;
				}
				w.style.opacity = String(o);
				w.style.filter = b > 0.05 ? `blur(${b.toFixed(2)}px)` : "none";
				w.style.transform = sc === 1 ? "none" : `scale(${sc.toFixed(4)})`;
			});
		});
		if (cur !== step) {
			step = cur;
			if (web) titleEls.forEach((el, i) => el.toggleAttribute("data-current", i === cur));
			steps.forEach((b, i) => {
				b.setAttribute("aria-current", i === cur ? "step" : "false");
				b.toggleAttribute("data-done", i < cur);
			});
		}
		fills.forEach((f, i) => {
			if (f) f.style.setProperty("--p", (i === cur && !reduce ? prog : i === cur ? 1 : 0).toFixed(4));
		});
		const nb = web ? cur : s.beat;
		if (live && nb !== beat) {
			beat = nb;
			live.textContent = titleEls[beat]?.getAttribute("aria-label") ?? "";
		}
	}

	let raf = 0;
	const loop = (now: number) => {
		draw(now);
		raf = visible && !reduce ? requestAnimationFrame(loop) : 0;
	};
	const start = () => {
		if (raf || reduce) return;
		last = performance.now();
		raf = requestAnimationFrame(loop);
	};
	const stop = () => {
		cancelAnimationFrame(raf);
		raf = 0;
		for (const id of ids) videos[id].pause();
	};

	new IntersectionObserver(([e]) => {
		visible = e.isIntersecting && !document.hidden;
		visible ? start() : stop();
	}).observe(root);
	document.addEventListener("visibilitychange", () => {
		visible = !document.hidden;
		visible ? start() : stop();
	});

	steps.forEach((b, i) =>
		b.addEventListener("click", () => {
			const now = performance.now();
			if (webScreen) {
				if (i !== webStep) {
					showWebStep(i);
					draw(now);
				}
				return;
			}
			if (reduce) {
				t = stepTargets[i];
				draw(now);
				for (const id of ids) videos[id].addEventListener("seeked", () => draw(performance.now()), { once: true });
				return;
			}
			if (i === step && jump.swapped) return;
			// Already turning: just retarget, the swap at the half turn picks it up.
			if (!jump.start || jump.swapped) {
				jump.start = now;
				jump.swapped = false;
			}
			jump.target = stepTargets[i];
			start();
		}),
	);

	const updateSize = () => {
		resize();
		if (reduce && needsRender) draw(performance.now());
	};
	new ResizeObserver(updateSize).observe(stage);
	addEventListener("resize", updateSize);
	if (web && window.visualViewport) {
		// Avoid reallocating GPU buffers for every intermediate pinch scale.
		let zoomTimer = 0;
		window.visualViewport.addEventListener("resize", () => {
			clearTimeout(zoomTimer);
			zoomTimer = window.setTimeout(updateSize, 120);
		});
	}

	if (reduce) {
		// One settled frame once the first clip frame is ready.
		const once = () => draw(performance.now());
		const v0 = videos.log;
		if (!v0 || v0.readyState >= 2) once();
		else v0.addEventListener("loadeddata", once, { once: true });
	} else {
		draw(performance.now());
		start();
	}
	// The live phone replaces the poster once its screen has something on it.
	if (webScreen) await webScreen.ready;
	requestAnimationFrame(() => root.classList.add("is-ready"));
	// Fetch the other clips now.
	for (const id of ids.slice(1)) {
		if (videos[id].readyState < 2) {
			videos[id].preload = "auto";
			videos[id].load();
		}
	}
}
