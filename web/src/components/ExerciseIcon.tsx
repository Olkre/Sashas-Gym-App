import { useEffect, useState, type CSSProperties } from 'react'
import { appHref } from '../app-paths'
import { generatedExerciseIconUrl } from '../exercise-icon-url'
import { cn } from '../lib/utils'
import { BarbellIcon } from './AssistantActivityIcons'

const exerciseTypeIcons: Record<string, string> = {
  dumbbell: 'hammercurl',
  barbell: 'barbell',
  machine: 'machine',
  smith: 'smithmachine',
  cable: 'cable',
  calisthenics: 'bodyweight',
  holds: 'weightedhangs',
  cardio: 'stretch',
  activity: 'bouldering',
}

const exerciseTypeColors: Record<string, string> = {
  barbell: 'var(--viz-1)',
  dumbbell: 'var(--viz-6)',
  machine: 'var(--viz-3)',
  smith: 'var(--viz-2)',
  cable: 'var(--viz-4)',
  calisthenics: 'var(--viz-6)',
  holds: 'var(--viz-5)',
  cardio: 'var(--viz-2)',
  activity: 'var(--viz-3)',
}

export function IconAsset({ name, folder = 'icons' }: { name: string; folder?: string }) {
  return <img src={appHref(`/${folder}/${name}.svg`)} alt="" aria-hidden="true" />
}

function getExerciseIconFile(exerciseName: string) {
  const name = exerciseName.trim().toLowerCase()
  if (name.includes('bouldering')) return 'bouldering'
  if (name.includes('flat bench')) return 'benchpress'
  if (name.includes('squat')) return 'squat'
  if (name.includes('overhead') && name.includes('dumbbell')) return 'overheadpress'
  if (name.includes('rear delt')) return 'lateraldumbbellraise'
  if (name.includes('hammer curl')) return 'hammercurl'
  if (name.includes('preacher curl')) return 'singlearmdumbbellpreachercurl'
  if (name.includes('calf extension')) return 'calfextensionmachine'
  if (name.includes('curl')) return 'forearmbarbellcurl'
  return 'bodyweight'
}

export function resolveExerciseIconFile(exercise: { name: string; icon?: string | null; exerciseType?: string }) {
  if (exercise.icon && /^[a-z0-9_-]+(?:\.svg)?$/i.test(exercise.icon)) return exercise.icon.replace(/\.svg$/i, '')
  const byName = getExerciseIconFile(exercise.name)
  if (byName !== 'bodyweight') return byName
  return (exercise.exerciseType && exerciseTypeIcons[exercise.exerciseType]) || byName
}

/** Fast Gym's `ExerciseIcon.color(for:)`: a tint picked from the exercise name (see --exercise-tint-* in styles.css). */
export function exerciseNameColor(name: string) {
  return `var(--exercise-tint-${[...name].reduce((sum, char) => sum + (char.codePointAt(0) ?? 0), 0) % 6})`
}

/**
 * Generated icons live on another origin. Safari will not use a cross-origin
 * image as a CSS mask, so load each one once into a same-origin blob URL.
 */
const iconBlobs = new Map<string, Promise<string | null>>()
function loadIconBlob(url: string) {
  let pending = iconBlobs.get(url)
  if (!pending) {
    pending = fetch(url, { credentials: 'omit' })
      .then((response) => response.ok ? response.blob() : null)
      .then((blob) => blob ? URL.createObjectURL(blob) : null)
      .catch(() => null)
    iconBlobs.set(url, pending)
  }
  return pending
}
function useIconBlob(url: string | null) {
  const [loaded, setLoaded] = useState<{ url: string; blob: string | null } | null>(null)
  useEffect(() => {
    if (!url) return
    let live = true
    void loadIconBlob(url).then((blob) => { if (live) setLoaded({ url, blob }) })
    return () => { live = false }
  }, [url])
  return loaded?.url === url ? loaded : null
}

export function ExerciseIconTile({ exercise, className, plain = false, color: tint }: { exercise: { name: string; icon?: string | null; exerciseType?: string } | null; className?: string; plain?: boolean; color?: string }) {
  const generated = generatedExerciseIconUrl(exercise?.icon)
  const color = tint ?? exerciseTypeColors[exercise?.exerciseType ?? ''] ?? 'var(--viz-1)'
  const iconUrl = exercise ? appHref(`/exercise-icons/${resolveExerciseIconFile(exercise)}.svg`) : null
  // Plain icons are tinted like iOS template images, generated ones included.
  const generatedBlob = useIconBlob(plain ? generated : null)
  // Until a generated icon has loaded nothing shows; if it can't load, the plain image does.
  const maskUrl = !plain ? null : generated ? generatedBlob?.blob ?? null : iconUrl
  return <span className={cn('dashboard-exercise-icon grid size-8 shrink-0 place-items-center', !plain && 'rounded-lg bg-muted', className)} style={plain ? { color } : undefined}>
    {plain && generated && !generatedBlob
      ? <span aria-hidden="true" className="size-6" />
      : maskUrl
      ? <span aria-hidden="true" className="size-6" style={{ backgroundColor: color, maskImage: `url("${maskUrl}")`, maskPosition: 'center', maskRepeat: 'no-repeat', maskSize: 'contain', WebkitMaskImage: `url("${maskUrl}")`, WebkitMaskPosition: 'center', WebkitMaskRepeat: 'no-repeat', WebkitMaskSize: 'contain' }} />
      : generated
        ? <img src={generated} alt="" className="size-5 object-contain" />
        : exercise
          ? <IconAsset folder="exercise-icons" name={resolveExerciseIconFile(exercise)} />
          : <BarbellIcon size={plain ? 24 : 16} className={plain ? undefined : 'text-muted-foreground'} />}
  </span>
}

/** The iOS list icon: the exercise glyph in its color, on a soft disc of the same color. */
export function ExerciseIconBadge({ exercise, color, className }: { exercise: { name: string; icon?: string | null; exerciseType?: string } | null; color?: string; className?: string }) {
  const tint = color ?? exerciseTypeColors[exercise?.exerciseType ?? ''] ?? 'var(--viz-1)'
  return <span className={cn('exercise-icon-badge', className)} aria-hidden="true" style={{ '--tab-tint': tint } as CSSProperties}><ExerciseIconTile plain exercise={exercise} color={tint} /></span>
}

/** Same scale as the iOS session row: more sets, warmer icon. */
export function sessionSetTint(sets: number) {
  if (sets === 0) return '#8e8e93'
  if (sets <= 3) return '#5856d6'
  if (sets <= 7) return '#007aff'
  if (sets <= 12) return '#32ade6'
  if (sets <= 18) return '#34c759'
  if (sets <= 25) return '#ff9500'
  return '#ff3b30'
}
