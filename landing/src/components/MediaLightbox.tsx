import { useCallback, useEffect, useId, useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";

export type MediaItem =
	| {
			type: "image";
			src: string;
			width: number;
			height: number;
			alt: string;
	  }
	| {
			type: "video";
			src: string;
			iosSrc: string;
			alt: string;
	  };

type Props = {
	items: MediaItem[];
};

const TRIGGER_ATTR = "data-media-lightbox-trigger";
const VT_NAME = "media-lightbox-hero";
const VT_CLASS = "media-lightbox-vt";

function clampIndex(index: number, length: number) {
	if (length <= 0) return 0;
	return ((index % length) + length) % length;
}

function restoreTriggerFocus(trigger: HTMLElement | null) {
	if (!trigger) return;
	trigger.classList.add("media-lightbox-return-focus");
	trigger.focus({ preventScroll: true, focusVisible: false });
	requestAnimationFrame(() => {
		trigger.classList.remove("media-lightbox-return-focus");
	});
}

function supportsViewTransitions() {
	return typeof document !== "undefined" && "startViewTransition" in document;
}

function prefersReducedMotion() {
	return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

function getTriggerMedia(
	trigger: HTMLElement | null,
): HTMLImageElement | HTMLVideoElement | null {
	if (!trigger) return null;
	const screensImg = trigger.querySelector(".screens-img");
	if (screensImg instanceof HTMLImageElement) return screensImg;
	const media = trigger.querySelector("img, video");
	return media instanceof HTMLImageElement || media instanceof HTMLVideoElement
		? media
		: null;
}

function setVtName(
	el: HTMLImageElement | HTMLVideoElement | null,
	active: boolean,
) {
	if (!el) return;
	el.style.viewTransitionName = active ? VT_NAME : "";
}

const CHROME_EXIT_MS = 120;
const SWIPE_THRESHOLD_PX = 48;
const SWIPE_COMMIT_RATIO = 0.22;

function isIosLike() {
	if (typeof navigator === "undefined") return false;
	const ua = navigator.userAgent;
	return (
		/iPhone|iPad|iPod/i.test(ua) ||
		(navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)
	);
}

function primeIosVideo(video: HTMLVideoElement) {
	video.muted = true;
	video.defaultMuted = true;
	video.playsInline = true;
	video.setAttribute("muted", "");
	video.setAttribute("playsinline", "");
	video.setAttribute("webkit-playsinline", "");
}

async function playIosVideo(video: HTMLVideoElement) {
	primeIosVideo(video);

	const attempt = () => video.play();
	try {
		await attempt();
		return;
	} catch {
		/* retry when media is ready */
	}

	if (video.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA) {
		try {
			await attempt();
		} catch {
			/* still blocked */
		}
		return;
	}

	await new Promise<void>((resolve) => {
		const onReady = () => {
			video.removeEventListener("loadeddata", onReady);
			video.removeEventListener("canplay", onReady);
			resolve();
		};
		video.addEventListener("loadeddata", onReady, { once: true });
		video.addEventListener("canplay", onReady, { once: true });
		if (video.networkState === HTMLMediaElement.NETWORK_EMPTY) {
			video.load();
		}
	});

	try {
		await attempt();
	} catch {
		/* autoplay blocked */
	}
}

function wait(ms: number) {
	return new Promise<void>((resolve) => {
		window.setTimeout(resolve, ms);
	});
}

async function withViewTransition(update: () => void) {
	if (!supportsViewTransitions() || prefersReducedMotion()) {
		update();
		return;
	}

	document.documentElement.classList.add(VT_CLASS);
	try {
		const transition = document.startViewTransition(() => {
			flushSync(update);
		});
		await transition.finished;
	} finally {
		document.documentElement.classList.remove(VT_CLASS);
	}
}

export default function MediaLightbox({ items }: Props) {
	const titleId = useId();
	const dialogRef = useRef<HTMLDialogElement>(null);
	const stageRef = useRef<HTMLDivElement>(null);
	const mediaRef = useRef<HTMLImageElement | HTMLVideoElement | null>(null);
	const returnFocusRef = useRef<HTMLElement | null>(null);
	const swipeRef = useRef<{
		pointerId: number;
		startX: number;
		startY: number;
		axis: "x" | "y" | null;
	} | null>(null);
	const dragOffsetRef = useRef(0);

	const [mounted, setMounted] = useState(false);
	const [open, setOpen] = useState(false);
	const [index, setIndex] = useState(0);
	const [heroVt, setHeroVt] = useState(false);
	const [chromeReady, setChromeReady] = useState(false);
	const [iosLike, setIosLike] = useState(isIosLike);
	const [dragOffset, setDragOffset] = useState(0);
	const [swipeAnimating, setSwipeAnimating] = useState(false);

	const itemCount = items.length;
	const current = items[index];
	const canNavigate = itemCount > 1;

	const heroVtStyle = heroVt
		? ({ viewTransitionName: VT_NAME } as const)
		: undefined;

	useEffect(() => {
		setMounted(true);
		setIosLike(isIosLike());
	}, []);

	const playActiveSlideVideo = useCallback(() => {
		const video = stageRef.current?.querySelector<HTMLVideoElement>(
			`video[data-slide-index="${index}"]`,
		);
		if (video) void playIosVideo(video);
	}, [index]);

	useEffect(() => {
		if (!open || heroVt) {
			setChromeReady(false);
			return;
		}

		const frame = requestAnimationFrame(() => {
			requestAnimationFrame(() => {
				setChromeReady(true);
			});
		});

		return () => cancelAnimationFrame(frame);
	}, [open, heroVt]);

	const pauseAllVideos = useCallback(() => {
		stageRef.current?.querySelectorAll("video").forEach((video) => {
			video.pause();
		});
	}, []);

	const close = useCallback(async () => {
		const dialog = dialogRef.current;
		if (!dialog?.open) return;

		pauseAllVideos();
		setChromeReady(false);
		await wait(CHROME_EXIT_MS);

		setOpen(false);
		if (dialog.open) dialog.close();
		restoreTriggerFocus(returnFocusRef.current);
		returnFocusRef.current = null;
	}, [pauseAllVideos]);

	const openAt = useCallback(
		async (nextIndex: number, trigger?: HTMLElement | null) => {
			if (itemCount === 0) return;

			const clamped = clampIndex(nextIndex, itemCount);
			if (trigger) returnFocusRef.current = trigger;

			const dialog = dialogRef.current;
			if (!dialog) return;

			if (dialog.open) {
				if (clamped !== index) {
					setIndex(clamped);
				}
				return;
			}

			const triggerMedia = getTriggerMedia(trigger ?? null);
			const useVt =
				triggerMedia &&
				supportsViewTransitions() &&
				!prefersReducedMotion() &&
				!trigger?.hasAttribute("data-media-lightbox-no-transition");

			const targetItem = items[clamped];
			if (
				targetItem?.type === "video" &&
				triggerMedia instanceof HTMLVideoElement
			) {
				void playIosVideo(triggerMedia);
			}

			const applyOpen = () => {
				setIndex(clamped);
				dialog.showModal();
				setOpen(true);

				if (targetItem?.type === "video") {
					const lightboxVideo = stageRef.current?.querySelector<HTMLVideoElement>(
						`video[data-slide-index="${clamped}"]`,
					);
					if (lightboxVideo) void playIosVideo(lightboxVideo);
				}
			};

			if (!useVt) {
				applyOpen();
				return;
			}

			setHeroVt(true);
			setVtName(triggerMedia, true);

			await withViewTransition(applyOpen);

			setVtName(triggerMedia, false);
			setVtName(mediaRef.current, false);
			setHeroVt(false);

			if (targetItem?.type === "video") {
				requestAnimationFrame(() => {
					playActiveSlideVideo();
				});
			}
		},
		[index, itemCount, items, playActiveSlideVideo],
	);

	const goTo = useCallback(
		(nextIndex: number) => {
			if (itemCount === 0) return;
			const clamped = clampIndex(nextIndex, itemCount);
			if (clamped === index) return;
			setIndex(clamped);
		},
		[index, itemCount],
	);

	const goPrev = useCallback(() => goTo(index - 1), [goTo, index]);
	const goNext = useCallback(() => goTo(index + 1), [goTo, index]);

	const resetSwipe = useCallback(() => {
		swipeRef.current = null;
		dragOffsetRef.current = 0;
		setDragOffset(0);
		setSwipeAnimating(false);
	}, []);

	const commitSwipe = useCallback(
		(direction: -1 | 1) => {
			if (!canNavigate) {
				resetSwipe();
				return;
			}
			setSwipeAnimating(true);
			const width = stageRef.current?.getBoundingClientRect().width ?? 320;
			setDragOffset(direction * width);
			window.setTimeout(() => {
				if (direction < 0) goPrev();
				else goNext();
				resetSwipe();
			}, 180);
		},
		[canNavigate, goPrev, goNext, resetSwipe],
	);

	const onSwipePointerDown = useCallback(
		(event: React.PointerEvent<HTMLDivElement>) => {
			if (!canNavigate || !open || heroVt || swipeAnimating) return;
			if (event.pointerType === "mouse" && event.button !== 0) return;

			swipeRef.current = {
				pointerId: event.pointerId,
				startX: event.clientX,
				startY: event.clientY,
				axis: null,
			};
			event.currentTarget.setPointerCapture(event.pointerId);
		},
		[canNavigate, open, heroVt, swipeAnimating],
	);

	const onSwipePointerMove = useCallback(
		(event: React.PointerEvent<HTMLDivElement>) => {
			const swipe = swipeRef.current;
			if (!swipe || swipe.pointerId !== event.pointerId) return;

			const dx = event.clientX - swipe.startX;
			const dy = event.clientY - swipe.startY;

			if (swipe.axis === null) {
				if (Math.abs(dx) < 8 && Math.abs(dy) < 8) return;
				swipe.axis = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
			}

			if (swipe.axis === "y") {
				resetSwipe();
				return;
			}

			event.preventDefault();
			const atStart = index === 0 && dx > 0;
			const atEnd = index === itemCount - 1 && dx < 0;
			const resisted =
				atStart || atEnd ? dx * 0.28 : Math.max(-140, Math.min(140, dx));
			dragOffsetRef.current = resisted;
			setDragOffset(resisted);
		},
		[index, itemCount, resetSwipe],
	);

	const onSwipePointerUp = useCallback(
		(event: React.PointerEvent<HTMLDivElement>) => {
			const swipe = swipeRef.current;
			if (!swipe || swipe.pointerId !== event.pointerId) return;

			if (event.currentTarget.hasPointerCapture(event.pointerId)) {
				event.currentTarget.releasePointerCapture(event.pointerId);
			}

			if (swipe.axis !== "x") {
				resetSwipe();
				return;
			}

			const offset = dragOffsetRef.current;
			const width = stageRef.current?.getBoundingClientRect().width ?? 320;
			const commitDistance = Math.max(SWIPE_THRESHOLD_PX, width * SWIPE_COMMIT_RATIO);

			if (offset <= -commitDistance) {
				commitSwipe(1);
				return;
			}
			if (offset >= commitDistance) {
				commitSwipe(-1);
				return;
			}

			setSwipeAnimating(true);
			setDragOffset(0);
			window.setTimeout(resetSwipe, 180);
		},
		[commitSwipe, resetSwipe],
	);

	const onSwipePointerCancel = useCallback(
		(event: React.PointerEvent<HTMLDivElement>) => {
			if (
				swipeRef.current &&
				swipeRef.current.pointerId === event.pointerId
			) {
				resetSwipe();
			}
		},
		[resetSwipe],
	);

	useEffect(() => {
		if (!open) resetSwipe();
	}, [open, resetSwipe]);

	const setActiveMediaRef = useCallback(
		(node: HTMLImageElement | HTMLVideoElement | null) => {
			mediaRef.current = node;
		},
		[],
	);

	useEffect(() => {
		if (!open) return;

		stageRef.current?.querySelectorAll("video").forEach((video) => {
			const slideIndex = Number(video.dataset.slideIndex);
			if (slideIndex === index) {
				void playIosVideo(video);
			} else {
				video.pause();
				video.currentTime = 0;
			}
		});
	}, [open, index]);

	const onActiveVideoReady = useCallback(
		(event: React.SyntheticEvent<HTMLVideoElement>) => {
			if (!open) return;
			const slideIndex = Number(event.currentTarget.dataset.slideIndex);
			if (slideIndex === index) void playIosVideo(event.currentTarget);
		},
		[open, index],
	);

	useEffect(() => {
		const onTriggerClick = (event: MouseEvent) => {
			const target = (event.target as Element | null)?.closest<HTMLElement>(
				`[${TRIGGER_ATTR}]`,
			);
			if (!target) return;
			const raw = target.getAttribute(TRIGGER_ATTR);
			if (raw == null) return;
			const nextIndex = Number.parseInt(raw, 10);
			if (Number.isNaN(nextIndex)) return;
			event.preventDefault();
			void openAt(nextIndex, target);
		};

		document.addEventListener("click", onTriggerClick);
		return () => document.removeEventListener("click", onTriggerClick);
	}, [openAt]);

	useEffect(() => {
		const triggers = document.querySelectorAll<HTMLElement>(`[${TRIGGER_ATTR}]`);
		triggers.forEach((trigger) => {
			const raw = trigger.getAttribute(TRIGGER_ATTR);
			const triggerIndex = raw == null ? -1 : Number.parseInt(raw, 10);
			trigger.setAttribute(
				"aria-expanded",
				open && triggerIndex === index ? "true" : "false",
			);
		});
	}, [open, index]);

	useEffect(() => {
		if (!open) return;

		const onKeyDown = (event: KeyboardEvent) => {
			if (event.key === "ArrowLeft") {
				event.preventDefault();
				goPrev();
				return;
			}
			if (event.key === "ArrowRight") {
				event.preventDefault();
				goNext();
				return;
			}
			if (event.key === "Escape") {
				event.preventDefault();
				void close();
			}
		};

		window.addEventListener("keydown", onKeyDown);
		return () => window.removeEventListener("keydown", onKeyDown);
	}, [open, goPrev, goNext, close]);

	const onDialogClose = useCallback(() => {
		setOpen(false);
		setHeroVt(false);
		setChromeReady(false);
		pauseAllVideos();
		restoreTriggerFocus(returnFocusRef.current);
		returnFocusRef.current = null;
	}, [pauseAllVideos]);

	const onBackdropClick = useCallback(() => {
		void close();
	}, [close]);

	const mediaClassName =
		"block h-auto max-h-[min(78dvh,calc(100dvh-10rem))] w-auto max-w-full rounded-lg shadow-[0_20px_50px_rgba(0,0,0,0.45)]";

	const controlChromeClass =
		"flex shrink-0 items-center justify-center rounded-full border-0 bg-white/10 text-white backdrop-blur-sm";
	const controlButtonClass = `${controlChromeClass} media-lightbox-control-btn size-10 cursor-pointer p-0 transition-[background-color] duration-150 ease-out hover:bg-white/20 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white`;
	const controlCounterClass = `${controlChromeClass} h-10 min-w-10 cursor-default px-3.5 text-[0.8125rem] font-medium tabular-nums tracking-wide`;

	if (!mounted || itemCount === 0) return null;

	return createPortal(
		<dialog
			id="media-lightbox"
			ref={dialogRef}
			data-chrome-ready={chromeReady ? "true" : "false"}
			className="media-lightbox open:fixed open:inset-0 open:z-50 open:m-0 open:box-border open:flex open:h-dvh open:max-h-dvh open:w-screen open:max-w-none open:flex-col open:items-center open:justify-center open:overflow-hidden open:border-0 open:bg-transparent open:p-0 open:text-white"
			aria-labelledby={titleId}
			onClose={onDialogClose}
			onCancel={(event) => {
				event.preventDefault();
				void close();
			}}
		>
			{open ? (
				<div className="pointer-events-none fixed inset-0 flex flex-col">
					<button
						type="button"
						className="media-lightbox-backdrop pointer-events-auto absolute inset-0 z-0 cursor-default border-0 bg-transparent p-0"
						aria-label="Close"
						onClick={onBackdropClick}
					/>

					<h2 id={titleId} className="sr-only">
						{current?.alt ?? "Media preview"}
					</h2>

					<button
						type="button"
						className={`media-lightbox-close pointer-events-auto fixed right-[clamp(1rem,4vw,1.5rem)] top-[clamp(1rem,4vw,1.5rem)] z-20 ${controlButtonClass}`}
						aria-label="Close"
						onClick={() => void close()}
					>
						<svg
							width="20"
							height="20"
							viewBox="0 0 24 24"
							aria-hidden="true"
							fill="none"
							stroke="currentColor"
							strokeWidth="2"
							strokeLinecap="round"
						>
							<path d="M18 6L6 18M6 6l12 12" />
						</svg>
					</button>

					<div className="media-lightbox-stage pointer-events-none relative z-10 flex min-h-0 w-full flex-1 items-center justify-center px-[clamp(1rem,4vw,2rem)] pb-[calc(clamp(4.5rem,12vw,6rem)+env(safe-area-inset-bottom))] pt-[clamp(3.5rem,10vw,5rem)]">
						<div
							className={`media-lightbox-swipe pointer-events-auto flex max-h-full max-w-[min(100vw-2rem,1200px)] touch-none items-center justify-center${swipeAnimating ? " media-lightbox-swipe--animating" : ""}`}
							style={{
								transform:
									dragOffset !== 0
										? `translate3d(${dragOffset}px, 0, 0)`
										: undefined,
							}}
							onPointerDown={onSwipePointerDown}
							onPointerMove={onSwipePointerMove}
							onPointerUp={onSwipePointerUp}
							onPointerCancel={onSwipePointerCancel}
						>
							<div
								ref={stageRef}
								className="grid w-full place-items-center [&>*]:col-start-1 [&>*]:row-start-1"
							>
								{items.map((item, i) => {
									const isActive = i === index;
									const slideStyle =
										heroVt && isActive ? heroVtStyle : undefined;
									const inactiveClass =
										" pointer-events-none invisible absolute opacity-0";
									const activeClass =
										" pointer-events-auto visible relative z-[1] opacity-100";

									if (item.type === "image") {
										return (
											<img
												key={item.src}
												data-slide-index={i}
												ref={isActive ? setActiveMediaRef : undefined}
												className={`${mediaClassName}${isActive ? activeClass : inactiveClass}`}
												style={slideStyle}
												src={item.src}
												width={item.width}
												height={item.height}
												alt={item.alt}
												decoding="async"
												aria-hidden={!isActive}
											/>
										);
									}

									if (iosLike && !isActive) return null;
									if (iosLike) {
										return (
											<img
												key={item.src}
												data-slide-index={i}
												ref={setActiveMediaRef}
												className={`${mediaClassName}${activeClass}`}
												style={slideStyle}
												src={item.iosSrc}
												alt={item.alt}
											/>
										);
									}

									return (
										<video
											key={item.src}
											data-slide-index={i}
											ref={isActive ? setActiveMediaRef : undefined}
											className={`${mediaClassName}${isActive ? activeClass : inactiveClass}`}
											style={slideStyle}
											src={item.src}
											autoPlay={isActive}
											loop
											muted
											playsInline
											preload={open && isActive ? "auto" : "metadata"}
											aria-hidden={!isActive}
											onLoadedData={onActiveVideoReady}
											onCanPlay={onActiveVideoReady}
										/>
									);
								})}
							</div>
						</div>
					</div>

					{canNavigate ? (
						<div className="media-lightbox-controls pointer-events-auto fixed inset-x-0 bottom-0 z-20 flex items-center justify-center gap-2 px-4 pb-[max(1.25rem,env(safe-area-inset-bottom))]">
							<button
								type="button"
								className={controlButtonClass}
								aria-label="Previous"
								onClick={goPrev}
							>
								<svg
									width="20"
									height="20"
									viewBox="0 0 24 24"
									aria-hidden="true"
									fill="none"
									stroke="currentColor"
									strokeWidth="2"
									strokeLinecap="round"
									strokeLinejoin="round"
								>
									<path d="M15 18l-6-6 6-6" />
								</svg>
							</button>

							<p
								className={controlCounterClass}
								aria-live="polite"
								aria-atomic="true"
							>
								{index + 1}<span className="text-white/45" aria-hidden="true">/{itemCount}</span>
							</p>

							<button
								type="button"
								className={controlButtonClass}
								aria-label="Next"
								onClick={goNext}
							>
								<svg
									width="20"
									height="20"
									viewBox="0 0 24 24"
									aria-hidden="true"
									fill="none"
									stroke="currentColor"
									strokeWidth="2"
									strokeLinecap="round"
									strokeLinejoin="round"
								>
									<path d="M9 18l6-6-6-6" />
								</svg>
							</button>
						</div>
					) : null}
				</div>
			) : null}
		</dialog>,
		document.body,
	);
}
