import * as React from "react"
import { createPortal } from "react-dom"
import { accentChain, ACCENTS, createShader, playSweep } from "glimm"
import { CheckIcon, ChevronDownIcon } from "@/components/icons"
import { cn } from "cn"

import {
  FLAGSHIP_MODEL,
  isCustomModelId,
  MODELS,
  type ChatModelOption,
} from "@/lib/models"

/* Full-spectrum rainbow for the sweep (glimm's built-in "prism" is only
 * cyan to magenta). */
const RAINBOW = accentChain([
  ACCENTS.red,
  ACCENTS.orange,
  ACCENTS.yellow,
  ACCENTS.green,
  ACCENTS.cyan,
  ACCENTS.blue,
  ACCENTS.purple,
])

const EASE = "cubic-bezier(0.23,1,0.32,1)"

/* createShader seeds its hue from Math.random(), so the sweep would be a
 * different colour on every load. Pin it so it looks the same each time. */
function makeShader(canvas: HTMLCanvasElement) {
  const random = Math.random
  Math.random = () => 0
  try {
    return createShader({
      canvas,
      palette: RAINBOW,
      direction: "ltr",
      bandTight: 10,
      swellAmount: 0.85,
    })
  } finally {
    Math.random = random
  }
}

/**
 * A canvas that sits inside the composer, invisible at rest. `play()` runs
 * a one-shot rainbow sweep across it.
 */
export function useRainbowSweep() {
  const canvasRef = React.useRef<HTMLCanvasElement>(null)
  const shaderRef = React.useRef<ReturnType<typeof createShader>>(null)
  const sweepingRef = React.useRef(false)

  React.useEffect(() => {
    if (canvasRef.current) shaderRef.current = makeShader(canvasRef.current)
    return () => {
      shaderRef.current?.destroy()
      shaderRef.current = null
    }
  }, [])

  const play = React.useCallback(() => {
    const canvas = canvasRef.current
    if (!canvas || sweepingRef.current) return
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    // A fresh shader per sweep restarts its clock, so the hue is identical
    // every time.
    shaderRef.current?.destroy()
    const shader = makeShader(canvas)
    shaderRef.current = shader
    if (!shader) return
    sweepingRef.current = true
    playSweep(shader, {
      palette: RAINBOW,
      direction: "ltr",
      sweepMs: 570,
      outroMs: 80,
      peakAlpha: 1.3,
      bandTight: 10,
      brightness: 1.4,
      swellAmount: 1,
      waveSpeed: 1.8,
      easing: "easeOutExpo",
    }).done.finally(() => {
      sweepingRef.current = false
    })
  }, [])

  // Put this inside an `isolate` container. Explicit w/h: a canvas won't
  // stretch to inset-0 on its own.
  const canvas = (
    <div
      aria-hidden="true"
      className="pointer-events-none absolute inset-0 -z-10 overflow-hidden rounded-[inherit]"
    >
      <canvas ref={canvasRef} className="h-full w-full" />
    </div>
  )

  return { canvas, play }
}

/**
 * Model button plus a menu that pops up above it. `container` is the
 * positioned element the menu is portalled into, above the composer.
 */
export function ModelPicker({
  value,
  onChange,
  container,
  onFlagship,
  onAddCustom,
  models = MODELS,
}: {
  value: string
  onChange: (id: string) => void
  /** Shows a field for typing any model ID. */
  onAddCustom?: (id: string) => void
  container: HTMLElement | null
  onFlagship?: () => void
  models?: readonly ChatModelOption[]
}) {
  const [open, setOpenState] = React.useState(false)
  const [hovered, setHovered] = React.useState<number | null>(null)
  const [customId, setCustomId] = React.useState("")
  const customValid = isCustomModelId(customId.trim())
  const [highlight, setHighlight] = React.useState<{
    top: number
    height: number
  } | null>(null)
  const [position, setPosition] = React.useState({ left: 0, bottom: 0 })
  const setOpen = React.useCallback((next: boolean) => {
    setOpenState(next)
    setHovered(null)
    setCustomId("")
  }, [])
  const triggerRef = React.useRef<HTMLButtonElement>(null)
  const menuRef = React.useRef<HTMLDivElement>(null)
  const rowRefs = React.useRef<(HTMLButtonElement | null)[]>([])

  const selectedIndex = Math.max(
    0,
    models.findIndex((m) => m.id === value)
  )
  const selected = models.find(model => model.id === value)
  const selectedLabel = selected?.label ?? (models.length ? "Choose a model" : "No models available")

  // One highlight glides to the hovered row instead of each row toggling
  // its own background.
  React.useLayoutEffect(() => {
    if (!open) return
    const row = rowRefs.current[hovered ?? selectedIndex]
    if (row) setHighlight({ top: row.offsetTop, height: row.offsetHeight })
  }, [open, hovered, selectedIndex])

  // Line the menu up with the trigger, measured against the anchor.
  React.useLayoutEffect(() => {
    if (!open || !container || !triggerRef.current) return
    const anchor = container.getBoundingClientRect()
    const trigger = triggerRef.current.getBoundingClientRect()
    const width = menuRef.current?.offsetWidth ?? 224
    setPosition({
      left: Math.max(
        0,
        Math.min(trigger.left - anchor.left, anchor.width - width)
      ),
      bottom: anchor.bottom - trigger.top + 8,
    })
  }, [open, container, selectedLabel])

  React.useEffect(() => {
    if (!open) return
    const onPointerDown = (event: PointerEvent) => {
      const target = event.target as Node
      if (
        !menuRef.current?.contains(target) &&
        !triggerRef.current?.contains(target)
      ) {
        setOpen(false)
      }
    }
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        setOpen(false)
        triggerRef.current?.focus()
      }
    }
    document.addEventListener("pointerdown", onPointerDown)
    document.addEventListener("keydown", onKeyDown)
    return () => {
      document.removeEventListener("pointerdown", onPointerDown)
      document.removeEventListener("keydown", onKeyDown)
    }
  }, [open, setOpen])

  function select(id: string) {
    onChange(id)
    setOpen(false)
    if (id === FLAGSHIP_MODEL && id !== value) onFlagship?.()
  }

  // The menu is portalled into the composer's <form>, so this can't be a
  // nested form: Enter and the button submit it by hand.
  function submitCustom() {
    const id = customId.trim()
    if (!onAddCustom || !isCustomModelId(id)) return
    onAddCustom(id)
    setOpen(false)
  }

  function onMenuKeyDown(event: React.KeyboardEvent) {
    if (event.target instanceof HTMLInputElement) return
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return
    event.preventDefault()
    const current = hovered ?? selectedIndex
    const step = event.key === "ArrowDown" ? 1 : models.length - 1
    const next = (current + step) % models.length
    setHovered(next)
    rowRefs.current[next]?.focus()
  }

  const menu = open && container && (
    <div
      ref={menuRef}
      role="listbox"
      aria-label="Models"
      onMouseLeave={() => setHovered(null)}
      onKeyDown={onMenuKeyDown}
      className="absolute z-50 max-h-[min(60dvh,24rem)] w-64 overflow-y-auto rounded-lg bg-popover p-1 text-popover-foreground shadow-md ring-1 ring-foreground/10"
      style={{
        left: position.left,
        bottom: position.bottom,
        animation: `pop-in 180ms ${EASE} both`,
        transformOrigin: "bottom left",
      }}
    >
      <span
        aria-hidden
        className="pointer-events-none absolute inset-x-1 rounded-md bg-accent"
        style={{
          top: highlight?.top ?? 0,
          height: highlight?.height ?? 0,
          opacity: highlight && hovered !== null ? 1 : 0,
          transition: `top 220ms ${EASE}, height 220ms ${EASE}, opacity 150ms ease`,
        }}
      />
      {models.map((model, i) => (
        <button
          key={model.id}
          ref={(el) => {
            rowRefs.current[i] = el
          }}
          type="button"
          role="option"
          aria-selected={model.id === value}
          onMouseEnter={() => setHovered(i)}
          onFocus={() => setHovered(i)}
          onClick={() => select(model.id)}
          className="relative z-10 flex min-h-8 w-full items-center gap-2 rounded-md px-2 py-1 text-left outline-none"
        >
          <span className="min-w-0 flex-1">
            <span className="block truncate text-sm">{model.label}</span>
            {(model.pricePerMillionUsd || model.speed?.tokensPerSecond) && (
              <span className="block text-xs text-muted-foreground">
                {model.pricePerMillionUsd ? (
                  <>
                    Est. ${model.pricePerMillionUsd.input.toFixed(2)} in / ${model.pricePerMillionUsd.output.toFixed(2)} out
                    {model.speed?.tokensPerSecond ? (
                      <span className="text-foreground/80 font-medium"> · ~{model.speed.tokensPerSecond} tok/s</span>
                    ) : (
                      " per 1M"
                    )}
                  </>
                ) : (
                  <span className="text-foreground/80 font-medium">~{model.speed?.tokensPerSecond} tok/s</span>
                )}
              </span>
            )}
          </span>
          <span className="shrink-0 text-xs text-muted-foreground">
            {model.tag}
          </span>
          <CheckIcon
            className={cn(
              "size-3.5 shrink-0",
              model.id !== value && "invisible"
            )}
          />
        </button>
      ))}
      {onAddCustom && (
        <div
          className="sticky -bottom-1 z-20 -mx-1 -mb-1 mt-1 flex items-center gap-1 border-t border-foreground/10 bg-popover px-2 pt-2 pb-2"
        >
          <input
            value={customId}
            onChange={(event) => setCustomId(event.target.value)}
            onKeyDown={(event) => {
              if (event.key !== "Enter") return
              event.preventDefault()
              submitCustom()
            }}
            onFocus={() => setHovered(null)}
            placeholder="Other model ID, e.g. openai/gpt-5"
            aria-label="Other model ID"
            spellCheck={false}
            autoCapitalize="none"
            autoCorrect="off"
            maxLength={128}
            className="h-7 min-w-0 flex-1 rounded-md bg-muted px-2 text-xs outline-none placeholder:text-muted-foreground focus-visible:ring-2 focus-visible:ring-ring/50"
          />
          <button
            type="button"
            onClick={submitCustom}
            disabled={!customValid}
            className="h-7 shrink-0 rounded-md px-2 text-xs font-medium text-foreground transition-colors outline-none hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring/50 disabled:pointer-events-none disabled:opacity-40"
          >
            Use
          </button>
        </div>
      )}
    </div>
  )

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        data-model-picker=""
        disabled={models.length === 0}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`Model: ${selectedLabel}`}
        onClick={() => setOpen(!open)}
        onKeyDown={(event) => {
          if (event.key === "ArrowUp" || event.key === "ArrowDown") {
            event.preventDefault()
            setOpen(true)
            requestAnimationFrame(() => rowRefs.current[selectedIndex]?.focus())
          }
        }}
        className={cn(
          "flex h-7 shrink-0 items-center gap-1 rounded-md px-1.5 text-xs font-medium text-muted-foreground transition-colors outline-none hover:bg-accent hover:text-foreground focus-visible:ring-3 focus-visible:ring-ring/50",
          open && "bg-accent text-foreground"
        )}
      >
        {/* The phone layout swaps in iOS's sparkles and up/down arrows. */}
        <svg data-ios-icon="" className="hidden size-[18px]" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M10 6.5c.4 4.4 3.6 7.6 8 8-4.4.4-7.6 3.6-8 8-.4-4.4-3.6-7.6-8-8 4.4-.4 7.6-3.6 8-8zM18 1.5c.2 2.2 1.8 3.8 4 4-2.2.2-3.8 1.8-4 4-.2-2.2-1.8-3.8-4-4 2.2-.2 3.8-1.8 4-4zM6 1.8c.15 1.4 1.1 2.35 2.5 2.5C7.1 4.45 6.15 5.4 6 6.8 5.85 5.4 4.9 4.45 3.5 4.3 4.9 4.15 5.85 3.2 6 1.8z" /></svg>
        {selectedLabel}
        <svg data-ios-icon="" className="hidden h-3.5 w-2.5" viewBox="0 0 10 14" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M1.5 5 5 1.5 8.5 5M1.5 9 5 12.5 8.5 9" /></svg>
        <ChevronDownIcon data-web-icon="" className="size-3" />
      </button>
      {menu && createPortal(menu, container)}
    </>
  )
}
