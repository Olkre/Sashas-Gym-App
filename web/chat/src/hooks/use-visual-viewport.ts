import * as React from "react"

/**
 * Mirrors the Safari/iOS visual viewport into CSS variables so a chat shell can
 * stay sized to what is actually on screen.
 *
 * iOS Safari shrinks the *visual* viewport when the keyboard opens, but leaves
 * the layout viewport (and `100dvh` / `100svh`) alone. Without this hook a
 * bottom composer ends up behind the keyboard or floats mid-screen.
 *
 * Sets on `:root`:
 * - `--vv-height`: visible height in px
 * - `--kb-inset`: layout height hidden below the visual viewport (keyboard proxy)
 */
export function useVisualViewport() {
  React.useEffect(() => {
    const root = document.documentElement
    const vv = window.visualViewport

    const sync = () => {
      const height = vv?.height ?? window.innerHeight
      const offsetTop = vv?.offsetTop ?? 0
      // Prefer the real visual height; fall back to the layout window.
      root.style.setProperty("--vv-height", `${Math.round(height)}px`)
      // How much of the layout window sits below the visible area.
      const inset = Math.max(0, window.innerHeight - height - offsetTop)
      root.style.setProperty("--kb-inset", `${Math.round(inset)}px`)
    }

    sync()
    vv?.addEventListener("resize", sync)
    vv?.addEventListener("scroll", sync)
    window.addEventListener("resize", sync)
    return () => {
      vv?.removeEventListener("resize", sync)
      vv?.removeEventListener("scroll", sync)
      window.removeEventListener("resize", sync)
      root.style.removeProperty("--vv-height")
      root.style.removeProperty("--kb-inset")
    }
  }, [])
}
