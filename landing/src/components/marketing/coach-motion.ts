const easeOut = 'cubic-bezier(0.23, 1, 0.32, 1)';
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
const active = new Set<Animation>();

function animate(element: HTMLElement, keyframes: Keyframe[], duration: number, delay = 0) {
  const animation = element.animate(keyframes, { duration, delay, easing: easeOut, fill: 'backwards' });
  active.add(animation);
  animation.finished.then(() => active.delete(animation), () => active.delete(animation));
}

export function revealGroup(root: HTMLElement, selector: string, stagger = 50) {
  const observer = new IntersectionObserver(entries => {
    if (!entries.some(entry => entry.isIntersecting)) return;
    observer.disconnect();
    if (reducedMotion.matches) return;
    root.querySelectorAll<HTMLElement>(selector).forEach((element, index) => {
      animate(element, [
        { opacity: 0, transform: 'translate3d(0, 20px, 0) scale(0.96)' },
        { opacity: 1, transform: 'translate3d(0, 0, 0) scale(1)' },
      ], 450, index * stagger);
    });
    revealBars(root);
  }, { threshold: 0.12 });
  observer.observe(root);
  document.addEventListener('astro:before-swap', () => observer.disconnect(), { once: true });
}

function revealBars(root: HTMLElement) {
  if (reducedMotion.matches) return;
  root.querySelectorAll<HTMLElement>('.bar > span').forEach((bar, index) => {
    bar.style.transformOrigin = 'left center';
    animate(bar, [{ transform: 'scaleX(0.05)' }, { transform: 'scaleX(1)' }], 600, 100 + index * 60);
  });
}

export function revealAnswer(answer: HTMLElement) {
  if (reducedMotion.matches) return;
  answer.getAnimations({ subtree: true }).forEach(animation => animation.cancel());
  animate(answer, [
    { opacity: 0, transform: 'translate3d(0, 8px, 0)' },
    { opacity: 1, transform: 'translate3d(0, 0, 0)' },
  ], 200);
  revealBars(answer);
}

const cancel = () => { active.forEach(animation => animation.cancel()); active.clear(); };
reducedMotion.addEventListener('change', cancel);
document.addEventListener('astro:before-swap', () => {
  cancel();
  reducedMotion.removeEventListener('change', cancel);
}, { once: true });
