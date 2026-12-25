import type { CSSProperties } from 'react'

type ProgressiveBlurProps = {
  className?: string
  style?: CSSProperties
  position?: 'top' | 'bottom'
  /**
   * The background colour that fades from opaque (edge) to transparent (centre).
   * Defaults to the CSS custom property `--coach-bg` so it adapts to theme.
   */
  bgColor?: string
}

const STRIPS: Array<{ blur: string; height: string }> = [
  { blur: '8px',   height: '45px' },
  { blur: '4.5px', height: '15px' },
  { blur: '4px',   height: '15px' },
  { blur: '3.5px', height: '15px' },
  { blur: '3px',   height: '15px' },
  { blur: '2.5px', height: '15px' },
  { blur: '2px',   height: '15px' },
  { blur: '1.5px', height: '15px' },
  { blur: '1px',   height: '15px' },
  { blur: '0.5px', height: '15px' },
]

export function ProgressiveBlur({
  className = '',
  style,
  position = 'top',
  bgColor = 'var(--coach-bg)',
}: ProgressiveBlurProps) {
  const isBottom = position === 'bottom'

  // For bottom: use column-reverse so the strongest blur (first strip)
  // anchors at the bottom edge and the weakest is at the top (closest to content).
  const flexDir: CSSProperties['flexDirection'] = isBottom ? 'column-reverse' : 'column'

  // Mask feathers each strip so adjacent strips blend seamlessly.
  const maskDir = isBottom ? 'to top' : 'to bottom'
  const maskImage = `linear-gradient(${maskDir}, transparent 0%, black 25%, black 70%, transparent 100%)`

  // Overlap direction: negative margin on the side facing the content.
  const overlapStyle: CSSProperties = isBottom ? { marginBottom: '-11px' } : { marginTop: '-11px' }

  // Colour overlay direction
  const gradientDir = isBottom ? 'to top' : 'to bottom'

  return (
    <div
      aria-hidden="true"
      className={className}
      style={{
        position: 'fixed',
        ...(isBottom ? { bottom: 0 } : { top: 0 }),
        left: 0,
        width: '100%',
        height: isBottom ? '120px' : '83px',
        pointerEvents: 'none',
        userSelect: 'none',
        zIndex: 15,
        overflow: 'hidden',
        ...style,
      }}
    >
      {/* Strip layer */}
      <div style={{ display: 'flex', flexDirection: flexDir, height: '100%' }}>
        {STRIPS.map(({ blur, height }, i) => (
          <div
            key={i}
            style={{
              height,
              flexShrink: 0,
              backdropFilter: `blur(${blur})`,
              WebkitBackdropFilter: `blur(${blur})`,
              // First strip (at the edge) has no mask — it's the solid anchor.
              ...(i > 0 ? { WebkitMaskImage: maskImage, maskImage } : {}),
              ...(i > 0 ? overlapStyle : {}),
            }}
          />
        ))}
      </div>

      {/* Colour fade overlay */}
      <div
        style={{
          position: 'absolute',
          inset: 0,
          background: `linear-gradient(${gradientDir}, ${bgColor} 0%, ${bgColor} 30%, transparent 100%)`,
          opacity: 0.75,
        }}
      />
    </div>
  )
}
