import { bodySvgPaths } from '../../bodySvgPaths'
import { cn } from '../../lib/utils'

function AnatomySilhouette({ gender, selected }: { gender: 'male' | 'female'; selected: boolean }) {
  const variant = bodySvgPaths[gender]
  const allPaths = Object.values(variant.paths as Record<string, readonly string[]>).flat()
  const fill = selected ? '#ec4899' : 'var(--muscle-inactive, #cbd5e1)'
  const headFill = selected ? '#f472b6' : 'var(--muscle-inactive, #cbd5e1)'

  return (
    <svg
      viewBox={variant.contentViewBox}
      className="h-24 w-full max-w-[130px]"
      aria-hidden="true"
      preserveAspectRatio="xMidYMid meet"
    >
      {variant.static.map((d, idx) => (
        <path key={`head-${idx}`} d={d} fill={headFill} opacity={selected ? 0.85 : 0.65} />
      ))}
      {allPaths.map((d, idx) => (
        <path key={`m-${idx}`} d={d} fill={fill} opacity={selected ? 0.92 : 0.72} />
      ))}
    </svg>
  )
}

/** Side-by-side Male / Female body-map preview used in Settings and Coach setting cards. */
export function BodyAnatomyPreview({
  value,
  disabled = false,
  onSelect,
}: {
  value: 'male' | 'female'
  disabled?: boolean
  onSelect: (gender: 'male' | 'female') => void
}) {
  return (
    <div className="grid grid-cols-2 gap-2.5" role="group" aria-label="Body-map anatomy preview">
      {(['male', 'female'] as const).map((gender) => {
        const selected = value === gender
        return (
          <button
            key={gender}
            type="button"
            disabled={disabled}
            aria-pressed={selected}
            onClick={() => onSelect(gender)}
            className={cn(
              'flex flex-col items-center gap-1.5 rounded-xl border p-2.5 transition-all disabled:opacity-60',
              selected
                ? 'border-pink-500/60 bg-pink-500/8 shadow-xs'
                : 'border-border/70 bg-muted/30 hover:bg-muted/60',
            )}
          >
            <AnatomySilhouette gender={gender} selected={selected} />
            <span
              className={cn(
                'text-xs font-semibold capitalize',
                selected ? 'text-pink-600 dark:text-pink-400' : 'text-muted-foreground',
              )}
            >
              {gender}
            </span>
          </button>
        )
      })}
    </div>
  )
}
