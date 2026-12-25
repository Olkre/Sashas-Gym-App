/**
 * Send animation: the text leaves the composer and glides into its new
 * message bubble. Capture where the text sat before the input is cleared,
 * then call `land` once the bubble is on screen.
 */
export type Origin = { x: number; y: number; width: number }

export function captureOrigin(
  input: HTMLElement | null
): Origin | null {
  if (!input) return null
  const rect = input.getBoundingClientRect()
  const style = getComputedStyle(input)
  return {
    x: rect.left + parseFloat(style.paddingLeft),
    y: rect.top + parseFloat(style.paddingTop),
    width: rect.width,
  }
}

/**
 * A spring as a CSS `linear()` easing, sampled from the closed-form
 * solution of a damped spring that starts at rest and settles at 1.
 * `bounce` 0 is critically damped; higher values overshoot more.
 */
function spring(duration: number, bounce: number, samples = 48) {
  const zeta = 1 - bounce
  const omega = 7 / (duration / 1000) // mostly settled by `duration`
  const at = (t: number) => {
    if (zeta >= 1) return 1 - (1 + omega * t) * Math.exp(-omega * t)
    const wd = omega * Math.sqrt(1 - zeta * zeta)
    return (
      1 -
      Math.exp(-zeta * omega * t) *
        (Math.cos(wd * t) + ((zeta * omega) / wd) * Math.sin(wd * t))
    )
  }
  // Scale so the curve ends exactly at 1 instead of snapping the last bit.
  const end = at(duration / 1000)
  const points: string[] = []
  for (let i = 0; i <= samples; i++) {
    const v = at((i / samples) * (duration / 1000)) / end
    points.push(v.toFixed(4))
  }
  return `linear(${points.join(", ")})`
}

const supportsLinear =
  typeof CSS !== "undefined" &&
  CSS.supports("transition-timing-function", "linear(0, 1)")

/**
 * Flies a copy of the bubble from the composer to the bubble's spot. A copy
 * is used because message rows clip anything drawn outside them.
 *
 * Sideways and vertical motion run on separate curves: the sideways part
 * eases out quickly while the rise follows on a soft spring, so the text
 * swings across in an arc instead of cutting a straight diagonal.
 */
export function land(
  bubble: HTMLElement,
  from: Origin,
  onSettled?: () => void
) {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
    onSettled?.()
    return
  }
  const rect = bubble.getBoundingClientRect()
  const style = getComputedStyle(bubble)
  const dx = from.x - (rect.left + parseFloat(style.paddingLeft))
  const dy = from.y - (rect.top + parseFloat(style.paddingTop))
  if (Math.abs(dx) < 1 && Math.abs(dy) < 1) {
    onSettled?.()
    return
  }

  const ghost = bubble.cloneNode(true) as HTMLElement
  Object.assign(ghost.style, {
    position: "fixed",
    left: `${rect.left}px`,
    top: `${rect.top}px`,
    width: `${rect.width}px`,
    height: `${rect.height}px`,
    margin: "0",
    zIndex: "50",
    pointerEvents: "none",
    backgroundColor: style.backgroundColor,
    color: style.color,
    transformOrigin: "100% 100%",
    willChange: "transform, translate",
  })
  ghost.removeAttribute("data-fly-id")
  document.body.append(ghost)
  bubble.style.visibility = "hidden"

  const rise = 560
  // Sideways: quick ease-out, so the text slides over first.
  const across = ghost.animate(
    [{ translate: `${dx}px 0` }, { translate: "0 0" }],
    { duration: 380, easing: "cubic-bezier(0.25, 1, 0.5, 1)" }
  )
  // Up: a critically damped spring trailing the slide. It glides in and
  // stops dead on the spot, with no overshoot or settle.
  const up = ghost.animate(
    [
      { transform: `translateY(${dy}px) scale(0.97)` },
      { transform: "translateY(0) scale(1)" },
    ],
    {
      duration: rise,
      easing: supportsLinear
        ? spring(rise, 0)
        : "cubic-bezier(0.22, 1, 0.36, 1)",
    }
  )
  // The bubble fills in as the text arrives.
  ghost.animate(
    [
      { backgroundColor: "transparent", offset: 0 },
      { backgroundColor: "transparent", offset: 0.25 },
      { backgroundColor: style.backgroundColor },
    ],
    { duration: 380, easing: "ease-out" }
  )

  // Follow the real bubble if the list scrolls or reflows mid-flight.
  let frame = requestAnimationFrame(function follow() {
    const now = bubble.getBoundingClientRect()
    ghost.style.left = `${now.left}px`
    ghost.style.top = `${now.top}px`
    frame = requestAnimationFrame(follow)
  })
  let finished = false
  const done = () => {
    if (finished) return
    finished = true
    cancelAnimationFrame(frame)
    across.cancel()
    ghost.remove()
    bubble.style.visibility = ""
    onSettled?.()
  }
  up.onfinish = done
  up.oncancel = done
}
