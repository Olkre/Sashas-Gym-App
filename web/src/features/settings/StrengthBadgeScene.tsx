import { memo, useId, useMemo } from 'react'
import { cn } from '../../lib/utils'
import {
  PLATE_STEEL,
  loadedPlateCount,
  plateColor,
  platesPerSide,
  settingShapes,
  standardBar,
  strengthBadgeLayout,
  type StrengthBadgeSetting,
} from './strength-badge-art'

const WIDTH = 80
const HEIGHT = 40

/**
 * A plate milestone's bar, plates and setting (iOS `StrengthBadgeArt`). Earned badges show the
 * plates in colour; unearned ones are grey, with plates already lifted filled and the rest outlined.
 */
export const StrengthBadgeScene = memo(function StrengthBadgeScene({
  setting,
  targetLb,
  reachedLb,
  earned,
  className,
}: {
  setting: StrengthBadgeSetting
  targetLb: number
  reachedLb: number
  earned: boolean
  className?: string
}) {
  const rimId = useId()
  const plates = useMemo(() => platesPerSide(targetLb), [targetLb])
  const loaded = earned ? plates.length : loadedPlateCount(plates, standardBar('lb'), reachedLb)
  const layout = useMemo(() => strengthBadgeLayout(setting, plates, loaded, WIDTH, HEIGHT), [setting, plates, loaded])
  const shapes = useMemo(() => settingShapes(layout), [layout])
  const steel = earned ? PLATE_STEEL : 'currentColor'
  const steelOpacity = earned ? 1 : 0.3

  return (
    <svg
      viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
      width={WIDTH}
      height={HEIGHT}
      className={cn('text-foreground', className)}
      aria-hidden="true"
    >
      <defs>
        <linearGradient id={rimId}>
          <stop offset="0" stopColor="#fff" stopOpacity="0.22" />
          <stop offset="0.3" stopColor="#fff" stopOpacity="0.22" />
          <stop offset="0.3" stopColor="#fff" stopOpacity="0" />
          <stop offset="0.75" stopColor="#000" stopOpacity="0" />
          <stop offset="0.75" stopColor="#000" stopOpacity="0.2" />
          <stop offset="1" stopColor="#000" stopOpacity="0.2" />
        </linearGradient>
      </defs>
      {/* The setting stays quiet so the plates carry the colour. */}
      <g fill="currentColor" opacity={earned ? 0.2 : 0.11}>
        {shapes.map((shape, index) => (
          <rect key={index} x={shape.x} y={shape.y} width={shape.width} height={shape.height} rx={shape.radius} />
        ))}
      </g>
      <g fill={steel} opacity={steelOpacity}>
        <rect {...layout.shaft} />
        {layout.sleeves.map((sleeve, index) => (
          <rect key={index} {...sleeve} rx={0.6} />
        ))}
      </g>
      <g fill={earned ? '#808080' : 'currentColor'} opacity={earned ? 1 : 0.3}>
        {layout.collars.map((collar, index) => (
          <rect key={index} {...collar} rx={0.5} />
        ))}
      </g>
      {layout.plates.map(({ rect, rank, loaded: isLoaded }, index) => {
        const radius = Math.min(1.4, rect.width / 2.2)
        if (earned) {
          return (
            <g key={index}>
              <rect {...rect} rx={radius} fill={plateColor(rank)} />
              <rect {...rect} rx={radius} fill={`url(#${rimId})`} />
            </g>
          )
        }
        if (isLoaded) return <rect key={index} {...rect} rx={radius} fill="currentColor" opacity={0.32} />
        // Too thin for an outline to read; a faint fill stands in for one.
        if (rect.width < 2) return <rect key={index} {...rect} rx={radius} fill="currentColor" opacity={0.14} />
        return (
          <rect
            key={index}
            x={rect.x + 0.375}
            y={rect.y + 0.375}
            width={rect.width - 0.75}
            height={rect.height - 0.75}
            rx={Math.min(1.2, rect.width / 2.2)}
            fill="none"
            stroke="currentColor"
            strokeOpacity={0.3}
            strokeWidth={0.75}
          />
        )
      })}
    </svg>
  )
})
