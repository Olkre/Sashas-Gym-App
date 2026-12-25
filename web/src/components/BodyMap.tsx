import { useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { activityLevelColor, useActivityColor } from '../app/activity-color'
import BodySvg from './BodySvg'
import { resolveMuscleMapIds } from './muscle-usage-types'
import { weeklyGoalLevel, type WeeklyGoalTarget } from './body-map-goals'

type MuscleMapItem = {
  id: string
  name: string
  sets: number
  activationWeightedSets: number
  exercises: Array<{ name: string; sets: number }>
}

// Match Fast Gym's muscle order and the stagger between paths on each figure.
const revealDelays = [0, 260, 70, 190, 120, 140, 220, 240, 160, 260, 280, 300, 450, 420, 380, 180, 520, 390]
const revealTimeScale = 1.04 / 1.26

type MuscleFill = { fill: string; fillOpacity: number }
type MuscleReveal = { targets: Map<SVGPathElement, MuscleFill>; week: number; animations: Map<SVGPathElement, Animation> }

function revealMuscles(previous: MuscleReveal, targets: MuscleReveal['targets']) {
  const paths = Array.from(targets, ([path, target]) => {
    const id = Number(path.dataset.muscleId)
    const bounds = path.getBBox()
    const pastAnimation = previous.animations.get(path)
    const style = pastAnimation?.playState === 'running' ? getComputedStyle(path) : undefined
    return {
      path, id, target,
      from: style ? { fill: style.fill, fillOpacity: Number(style.fillOpacity) } : previous.targets.get(path) ?? target,
      transform: style?.transform ?? 'none',
      y: bounds.y + bounds.height / 2,
      front: bounds.x + bounds.width / 2 < 267.55,
    }
  })
  previous.animations.forEach((animation) => animation.cancel())
  return new Map(paths.map(({ path, id, target, from, transform, y, front }) => {
    const stagger = paths.filter((other) => other.id === id && other.front === front && other.y < y - 1).length * 30
    const delay = Math.min(700, revealDelays[id] + Math.min(210, stagger)) * revealTimeScale
    const animation = path.animate([
      { offset: 0, transform, ...from },
      { offset: 0.28, transform: 'scale(0.6)', fill: mixFill(from.fill, target.fill, 30), fillOpacity: target.fillOpacity * 0.6 },
      { offset: 0.58, transform: 'scale(1.07)', fill: mixFill(from.fill, target.fill, 75), fillOpacity: target.fillOpacity * 0.93 },
      { offset: 0.78, transform: 'scale(0.984)', fill: mixFill(from.fill, target.fill, 94), fillOpacity: target.fillOpacity * 0.984 },
      { offset: 1, transform: 'scale(1)', ...target },
    ], { duration: 560 * revealTimeScale, delay, fill: 'backwards' })
    return [path, animation]
  }))
}

function mixFill(from: string, to: string, percent: number) {
  return `color-mix(in srgb, ${from}, ${to} ${percent}%)`
}

export function BodyMap({ items, mode = 'usage', caption, period = 'this week', revealWeek, weeklyTargets }: {
  items: MuscleMapItem[] | undefined
  mode?: 'usage' | 'activation'
  caption?: ReactNode
  period?: string
  revealWeek?: number
  /** Colors each muscle by progress toward its weekly category goal instead of relative to the busiest muscle. */
  weeklyTargets?: WeeklyGoalTarget[]
}) {
  const activityColor = useActivityColor()
  const [selectedMuscle, setSelectedMuscle] = useState<string | null>(null)
  const figure = useRef<HTMLDivElement>(null)
  const reveal = useRef<MuscleReveal | null>(null)
  const revealEnabled = revealWeek !== undefined
  const usageById = useMemo(() => {
    const usage = new Map<number, MuscleMapItem>()
    for (const item of items ?? []) {
      for (const muscleId of resolveMuscleMapIds(item.name)) {
        const current = usage.get(muscleId)
        usage.set(muscleId, current ? { ...current, sets: current.sets + item.sets, activationWeightedSets: current.activationWeightedSets + item.activationWeightedSets } : item)
      }
    }
    return usage
  }, [items])

  const maxSets = mode === 'activation' ? 100 : Math.max(1, ...Array.from(usageById.values()).map((item) => item.sets))
  const selected = selectedMuscle ? usageById.get(Number(selectedMuscle)) : undefined
  const totalSets = (items ?? []).reduce((sum, item) => sum + item.sets, 0)

  useLayoutEffect(() => {
    if (revealWeek === undefined || !figure.current) return
    const paths = figure.current.querySelectorAll<SVGPathElement>('[data-muscle-id]')
    const targets = new Map(Array.from(paths, (path) => [path, {
      fill: path.getAttribute('fill') ?? '',
      fillOpacity: Number(path.getAttribute('fill-opacity')),
    }]))
    const previous = reveal.current
    const animations = previous && previous.week !== revealWeek &&
      !window.matchMedia('(prefers-reduced-motion: reduce)').matches
      ? revealMuscles(previous, targets)
      : previous?.animations ?? new Map()
    reveal.current = { targets, week: revealWeek, animations }
  }, [usageById, maxSets, revealWeek, selectedMuscle, weeklyTargets])

  useLayoutEffect(() => {
    if (!revealEnabled) return
    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')
    const stopReveal = () => reveal.current?.animations.forEach((animation) => animation.cancel())
    const onMotionChange = () => { if (reducedMotion.matches) stopReveal() }
    reducedMotion.addEventListener('change', onMotionChange)
    return () => {
      reducedMotion.removeEventListener('change', onMotionChange)
      stopReveal()
      reveal.current = null
    }
  }, [revealEnabled])

  return (
    <div className="body-map" aria-label={mode === 'activation' ? 'Muscle activation map' : 'Muscle recovery map'}>
      <div className="body-map-figure" ref={figure}>
        <BodySvg
          width={460}
          height={340}
          defaultColor="var(--muscle-inactive, #dfe3e5)"
          getMuscleProps={(muscleId) => {
            const item = usageById.get(muscleId)
            const active = item !== undefined
            const isSelected = selectedMuscle === String(muscleId)
            const level = !active ? null : weeklyTargets ? weeklyGoalLevel(muscleId, { sets: item.sets, activationWeightedSets: item.activationWeightedSets }, weeklyTargets) : item.sets / maxSets
            const painted = level !== null
            return {
              fill: painted ? activityLevelColor(activityColor, level) : 'var(--muscle-inactive, #dfe3e5)',
              fillOpacity: isSelected ? 1 : painted ? 0.95 : 0.8,
              'data-muscle-id': revealEnabled ? muscleId : undefined,
              stroke: 'none',
              strokeWidth: 0,
              style: !revealEnabled
                ? { cursor: active ? 'pointer' : 'default', transition: 'fill 160ms ease' }
                : { cursor: active ? 'pointer' : 'default', transformBox: 'fill-box', transformOrigin: 'center' },
              onClick: active ? () => setSelectedMuscle(String(muscleId)) : undefined,
            }
          }}
        />
        <span>{caption ?? (mode === 'activation' ? 'Muscle activation' : <>{(!revealEnabled || period === 'this week') && <>This week <b>•</b> </>}{usageById.size} muscles <b>•</b> {totalSets} sets</>)}</span>
      </div>
      {selected && (
        <div className="body-map-detail" role="status">
          <strong>{selected.name}</strong>
          <span>{mode === 'activation' ? `${selected.sets}% activation` : `${Math.round(selected.sets * 10) / 10} sets ${period}`}</span>
        </div>
      )}
    </div>
  )
}
