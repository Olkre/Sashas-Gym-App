/**
 * iOS `SetValueScrub` & Android `SetValueScrub.kt`: drag-to-adjust maths for a set's value.
 * Dragging right raises the value one step for every `pointsPerStep` px. Moving vertically picks
 * the step lane: 5 lb (2.5 kg) at the row, 2.5 lb (1 kg) above it, then 10, 25, and 45 lb below.
 */
export type ScrubKind =
  | 'reps'
  | 'pounds'
  | 'kilograms'
  | 'seconds'
  | 'minutes'
  | 'percent'
  | 'miles'

export type ScrubEmphasis = 'tick' | 'round' | 'landmark'

export type ScrubStep = {
  value: number
  emphasis: ScrubEmphasis
}

export type ScrubChange = {
  steps: ScrubStep[]
  hitLimit: boolean
}

export const LEVEL_SPACING = 46
export const FINE_LEVEL_SPACING = 32

const STEPS_BY_KIND: Record<ScrubKind, readonly number[]> = {
  reps: [1],
  pounds: [2.5, 5, 10, 25, 45],
  kilograms: [1, 2.5, 5, 10, 20],
  seconds: [5, 15, 60],
  minutes: [60, 300, 900],
  percent: [1, 5, 10],
  miles: [0.1, 0.5, 1],
}

export function scrubMinimum(kind: ScrubKind): number {
  return kind === 'reps' ? 1 : 0
}

export function scrubMaximum(kind: ScrubKind): number {
  switch (kind) {
    case 'reps':
      return 999
    case 'pounds':
      return 999
    case 'kilograms':
      return 999 * 0.45359237
    case 'seconds':
    case 'minutes':
      return 86_399
    case 'percent':
    case 'miles':
      return 100
  }
}

export function scrubFirstLevel(kind: ScrubKind): number {
  return kind === 'pounds' || kind === 'kilograms' ? -1 : 0
}

export function scrubSteps(kind: ScrubKind): readonly number[] {
  return STEPS_BY_KIND[kind]
}

export function scrubOffset(level: number): number {
  return level * (level < 0 ? FINE_LEVEL_SPACING : LEVEL_SPACING)
}

export function scrubLevel(depth: number, current: number, firstLevel: number, count: number): number {
  const slack = 8
  const spacing = depth < 0 ? FINE_LEVEL_SPACING : LEVEL_SPACING
  const next = Math.trunc(depth / spacing)
  const boundary = scrubOffset(current)
  if (current > 0 && next < current && depth >= boundary - slack) return current
  if (current < 0 && next > current && depth <= boundary + slack) return current
  return Math.max(firstLevel, Math.min(firstLevel + count - 1, next))
}

function formatNumber(value: number): string {
  const rounded = Math.round(value * 100) / 100
  return Number.isInteger(rounded) ? String(rounded) : String(rounded)
}

function isMultiple(value: number, of: number): boolean {
  const ratio = value / of
  return Math.abs(ratio - Math.round(ratio)) < 1e-6
}

export function scrubEmphasis(value: number, kind: ScrubKind): ScrubEmphasis {
  switch (kind) {
    case 'reps':
      if (isMultiple(value, 10)) return 'landmark'
      return isMultiple(value, 5) ? 'round' : 'tick'
    case 'pounds':
      if (value >= 135 && isMultiple(value - 45, 90)) return 'landmark'
      return isMultiple(value, 25) ? 'round' : 'tick'
    case 'kilograms':
      if (value >= 60 && isMultiple(value - 20, 40)) return 'landmark'
      return isMultiple(value, 10) ? 'round' : 'tick'
    case 'seconds':
      if (isMultiple(value, 60)) return 'landmark'
      return isMultiple(value, 15) ? 'round' : 'tick'
    case 'minutes':
      if (isMultiple(value, 1800)) return 'landmark'
      return isMultiple(value, 300) ? 'round' : 'tick'
    case 'percent':
      if (isMultiple(value, 50)) return 'landmark'
      return isMultiple(value, 10) ? 'round' : 'tick'
    case 'miles':
      if (isMultiple(value, 5)) return 'landmark'
      return isMultiple(value, 1) ? 'round' : 'tick'
  }
}

export function scrubDisplay(value: number, kind: ScrubKind): { value: string; unit: string } {
  switch (kind) {
    case 'reps':
      return { value: String(Math.round(value)), unit: 'reps' }
    case 'pounds':
      return { value: formatNumber(value), unit: 'lb' }
    case 'kilograms':
      return { value: formatNumber(value), unit: 'kg' }
    case 'percent':
      return { value: String(Math.round(value)), unit: '%' }
    case 'miles':
      return { value: value.toFixed(1), unit: 'mi' }
    case 'seconds':
    case 'minutes': {
      const total = Math.round(value)
      const hours = Math.floor(total / 3600)
      const minutes = Math.floor((total % 3600) / 60)
      const seconds = total % 60
      if (hours > 0) return { value: `${hours}:${String(minutes).padStart(2, '0')}`, unit: 'h' }
      if (kind === 'seconds' && minutes === 0) return { value: String(seconds), unit: 's' }
      if (seconds === 0) return { value: String(minutes), unit: 'min' }
      return { value: `${minutes}:${String(seconds).padStart(2, '0')}`, unit: 'min' }
    }
  }
}

export function scrubTapeLabel(value: number, kind: ScrubKind): string {
  if (kind === 'seconds') {
    const total = Math.round(value)
    return total < 60 ? String(total) : `${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
  }
  if (kind === 'minutes') {
    const total = Math.floor(Math.round(value) / 60)
    return total < 60 ? String(total) : `${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
  }
  if (kind === 'miles') return value.toFixed(1)
  return formatNumber(value)
}

export function scrubStepLabel(step: number, kind: ScrubKind): string {
  if (kind === 'seconds' || kind === 'minutes') {
    return step < 60 ? `${Math.round(step)}s` : `${Math.round(step / 60)}m`
  }
  return formatNumber(step)
}

export function scrubLaneLabel(step: number, kind: ScrubKind): string {
  if (kind === 'seconds' || kind === 'minutes') return scrubStepLabel(step, kind)
  return `${formatNumber(step)} ${scrubDisplay(step, kind).unit}`
}

export class SetValueScrub {
  readonly kind: ScrubKind
  value: number
  residual = 0
  overshoot = 0
  level = 0

  constructor(kind: ScrubKind, value: number) {
    this.kind = kind
    this.value = Math.max(scrubMinimum(kind), Math.min(scrubMaximum(kind), value))
  }

  get firstLevel(): number {
    return scrubFirstLevel(this.kind)
  }

  get step(): number {
    const list = scrubSteps(this.kind)
    const idx = Math.max(0, Math.min(list.length - 1, this.level - this.firstLevel))
    return list[idx]
  }

  get pointsPerStep(): number {
    switch (this.kind) {
      case 'reps':
      case 'pounds':
      case 'kilograms':
        return 16
      case 'percent':
        return this.level === 0 ? 10 : 20
      case 'seconds':
      case 'minutes':
      case 'miles':
        return this.level === 0 ? 18 : 20
    }
  }

  get position(): number {
    return this.value + (this.residual / this.pointsPerStep) * this.step
  }

  stepped(from: number, up: boolean): number {
    const step = this.step
    const ratio = from / step
    const index = up ? Math.floor(ratio + 1e-6) + 1 : Math.ceil(ratio - 1e-6) - 1
    const next = Math.round(index * step * 1000) / 1000
    return Math.max(scrubMinimum(this.kind), Math.min(scrubMaximum(this.kind), next))
  }

  setDepth(depth: number): boolean {
    const next = scrubLevel(depth, this.level, this.firstLevel, scrubSteps(this.kind).length)
    if (next === this.level) return false
    const prevPoints = this.pointsPerStep
    this.level = next
    this.residual = (this.residual / prevPoints) * this.pointsPerStep
    return true
  }

  repeatStep(up: boolean): ScrubChange {
    const next = this.stepped(this.value, up)
    if (next === this.value) return { steps: [], hitLimit: true }
    this.value = next
    return { steps: [{ value: next, emphasis: scrubEmphasis(next, this.kind) }], hitLimit: false }
  }

  drag(by: number): ScrubChange {
    const steps: ScrubStep[] = []
    let hitLimit = false
    let dx = by

    if (this.overshoot !== 0 && dx !== 0 && (this.overshoot > 0) !== (dx > 0)) {
      const take = Math.min(Math.abs(this.overshoot), Math.abs(dx))
      const sign = this.overshoot > 0 ? 1 : -1
      this.overshoot -= sign * take
      dx += sign * take
      if (Math.abs(this.overshoot) < 0.01) this.overshoot = 0
    }

    this.residual += dx
    while (Math.abs(this.residual) >= this.pointsPerStep) {
      const up = this.residual > 0
      const next = this.stepped(this.value, up)
      if (next === this.value) {
        if (this.overshoot === 0) hitLimit = true
        this.overshoot += this.residual
        this.residual = 0
        break
      }
      this.value = next
      this.residual -= up ? this.pointsPerStep : -this.pointsPerStep
      steps.push({ value: next, emphasis: scrubEmphasis(next, this.kind) })
    }

    if (
      (this.residual > 0 && this.value >= scrubMaximum(this.kind)) ||
      (this.residual < 0 && this.value <= scrubMinimum(this.kind))
    ) {
      if (this.overshoot === 0) hitLimit = true
      this.overshoot += this.residual
      this.residual = 0
    }

    return { steps, hitLimit }
  }
}
