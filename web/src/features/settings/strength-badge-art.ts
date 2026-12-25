/**
 * Weight-to-plates maths and geometry for plate-milestone badge art. Mirrors the
 * plate calculator's sizes and heaviest-first fill (iOS `BarbellPlates` /
 * `PlateLoad`, Android `BarbellPlates`), so a weight breaks down the same way
 * on every platform.
 */

export type WeightUnit = 'lb' | 'kg'

export function plateSizes(unit: WeightUnit): number[] {
  return unit === 'lb' ? [45, 35, 25, 10, 5, 2.5, 1.25] : [25, 20, 15, 10, 5, 2.5, 1.25]
}

export function standardBar(unit: WeightUnit): number {
  return unit === 'lb' ? 45 : 20
}

/** Plates for one side, heaviest (innermost) first: 135 → [45], 185 → [45, 25], 315 → [45, 45, 45]. */
export function platesPerSide(total: number, unit: WeightUnit = 'lb', bar = standardBar(unit), sizes = plateSizes(unit)): number[] {
  if (!Number.isFinite(total) || !Number.isFinite(bar)) return []
  let remaining = Math.max(0, (total - bar) / 2)
  const plates: number[] = []
  for (const size of [...sizes].filter((s) => s > 0).sort((a, b) => b - a)) {
    while (remaining + 1e-6 >= size) {
      plates.push(size)
      remaining -= size
    }
  }
  return plates
}

/** How many of `plates` (innermost first) are on the bar at `reached`: toward 315, a best of 280 loads two 45s. */
export function loadedPlateCount(plates: number[], bar: number, reached: number): number {
  if (!Number.isFinite(reached)) return 0
  let total = bar
  let count = 0
  for (const plate of plates) {
    total += 2 * plate
    if (total > reached + 1e-6) break
    count += 1
  }
  return count
}

/** "2 × 45 + 25 lb per side", for screen readers. */
export function plateSummary(plates: number[], unit: WeightUnit = 'lb'): string | null {
  if (plates.length === 0) return null
  const groups: { size: number; count: number }[] = []
  for (const plate of plates) {
    const last = groups[groups.length - 1]
    if (last?.size === plate) last.count += 1
    else groups.push({ size: plate, count: 1 })
  }
  return `${groups.map(({ size, count }) => (count > 1 ? `${count} × ${size}` : `${size}`)).join(' + ')} ${unit} per side`
}

/** Where the bar rests, which also says which lift it is. */
export type StrengthBadgeSetting = 'bench' | 'squatRack' | 'floor' | 'pressRack'

export function strengthBadgeSetting(lift: string | null | undefined): StrengthBadgeSetting | null {
  switch (lift) {
    case 'bench':
      return 'bench'
    case 'squat':
      return 'squatRack'
    case 'deadlift':
      return 'floor'
    case 'overhead_press':
      return 'pressRack'
    default:
      return null
  }
}

/** The plate calculator's colours: 45 lb blue, 35 yellow, 25 green, 10 red, 5 black, 2.5 and 1.25 steel. */
export const PLATE_STEEL = '#B5B9BF'
const PLATE_BLACK = '#333439'
const LB_LARGE = ['#17408C', '#E6AB2E', '#1A6645', '#AD2126']
const KG_LARGE = ['#AD2126', '#17408C', '#E6AB2E', '#1A6645']
const HEIGHTS = [1, 1, 1, 0.8, 0.64, 0.5, 0.43]
const THICKNESSES = [1, 0.86, 0.72, 0.56, 0.42, 0.26, 0.22]

export function plateRank(size: number, unit: WeightUnit = 'lb'): number {
  const sizes = plateSizes(unit)
  const index = sizes.indexOf(size)
  return index >= 0 ? index : sizes.length - 1
}

export function plateColor(rank: number, unit: WeightUnit = 'lb'): string {
  if (rank < 4) return (unit === 'lb' ? LB_LARGE : KG_LARGE)[Math.max(0, rank)]
  return rank === 4 ? PLATE_BLACK : PLATE_STEEL
}

const clampRank = (rank: number) => Math.min(Math.max(0, rank), HEIGHTS.length - 1)

export type Rect = { x: number; y: number; width: number; height: number }
export type PlacedPlate = { size: number; rank: number; rect: Rect; loaded: boolean }

export type StrengthBadgeLayout = {
  setting: StrengthBadgeSetting
  width: number
  height: number
  floorY: number
  barY: number
  shaft: Rect
  sleeves: Rect[]
  collars: Rect[]
  plates: PlacedPlate[]
}

export const SCENE_MARGIN = 1.5

/**
 * Front view of a loaded bar in its setting. Plates get thinner, never taller,
 * so even six plates a side stay inside `width` × `height`.
 */
export function strengthBadgeLayout(
  setting: StrengthBadgeSetting,
  perSide: number[],
  loaded: number,
  width: number,
  height: number,
  unit: WeightUnit = 'lb',
): StrengthBadgeLayout {
  const w = width
  const h = height
  const ground = h - SCENE_MARGIN
  let floorY = ground
  let full = h * 0.56
  let barY = h * 0.4
  switch (setting) {
    case 'floor':
      floorY = ground - Math.max(2, h * 0.06)
      full = Math.min(h * 0.8, floorY - SCENE_MARGIN)
      barY = floorY - full / 2
      break
    case 'bench':
      full = h * 0.6
      barY = h * 0.38
      break
    case 'squatRack':
      full = h * 0.56
      barY = h * 0.44
      break
    case 'pressRack':
      full = h * 0.56
      barY = h * 0.4
      break
  }
  const barThickness = Math.max(1.2, h * 0.045)
  const sleeveThickness = Math.max(1.8, h * 0.075)
  const halfGrip = w * 0.2
  const collarWidth = Math.max(1.2, w * 0.018)
  const collarHeight = Math.max(4, h * 0.17)
  const sleeveStart = halfGrip + collarWidth
  const sleeveEnd = w / 2 - SCENE_MARGIN
  const gap = 0.5
  const ranks = perSide.map((size) => plateRank(size, unit))
  const thicknesses = ranks.reduce((sum, rank) => sum + THICKNESSES[clampRank(rank)], 0)
  // Leave a sliver of sleeve past the outer plate.
  const room = sleeveEnd - sleeveStart - gap - 1.5 - gap * Math.max(0, perSide.length - 1)
  const perThickness = thicknesses > 0 ? Math.min(h * 0.12, Math.max(0, room) / thicknesses) : 0
  let x = sleeveStart + gap
  const plates: PlacedPlate[] = []
  perSide.forEach((size, index) => {
    const rank = ranks[index]
    const plateWidth = Math.max(0.8, THICKNESSES[clampRank(rank)] * perThickness)
    const plateHeight = full * HEIGHTS[clampRank(rank)]
    const y = barY - plateHeight / 2
    const isLoaded = index < loaded
    plates.push({ size, rank, rect: { x: w / 2 - x - plateWidth, y, width: plateWidth, height: plateHeight }, loaded: isLoaded })
    plates.push({ size, rank, rect: { x: w / 2 + x, y, width: plateWidth, height: plateHeight }, loaded: isLoaded })
    x += plateWidth + gap
  })
  return {
    setting,
    width: w,
    height: h,
    floorY,
    barY,
    shaft: { x: w / 2 - halfGrip, y: barY - barThickness / 2, width: 2 * halfGrip, height: barThickness },
    sleeves: [
      { x: SCENE_MARGIN, y: barY - sleeveThickness / 2, width: sleeveEnd - sleeveStart, height: sleeveThickness },
      { x: w / 2 + sleeveStart, y: barY - sleeveThickness / 2, width: sleeveEnd - sleeveStart, height: sleeveThickness },
    ],
    collars: [
      { x: w / 2 - sleeveStart, y: barY - collarHeight / 2, width: collarWidth, height: collarHeight },
      { x: w / 2 + halfGrip, y: barY - collarHeight / 2, width: collarWidth, height: collarHeight },
    ],
    plates,
  }
}

/** Everything drawn on the bar, for checking that nothing leaves the tile. */
export function layoutBounds(layout: StrengthBadgeLayout): Rect {
  const rects = [layout.shaft, ...layout.sleeves, ...layout.collars, ...layout.plates.map((plate) => plate.rect)]
  const left = Math.min(...rects.map((r) => r.x))
  const top = Math.min(...rects.map((r) => r.y))
  const right = Math.max(...rects.map((r) => r.x + r.width))
  const bottom = Math.max(...rects.map((r) => r.y + r.height))
  return { x: left, y: top, width: right - left, height: bottom - top }
}

/** The muted shapes of the setting (bench, rack, platform), drawn behind the bar. */
export function settingShapes(layout: StrengthBadgeLayout): (Rect & { radius: number })[] {
  const { width: w, height: h, floorY, barY, shaft } = layout
  const margin = SCENE_MARGIN
  const line = Math.max(1.2, w * 0.022)
  const shapes: (Rect & { radius: number })[] = []
  const box = (x: number, y: number, width: number, height: number, radius = 0.6) => shapes.push({ x, y, width, height, radius })
  const post = (x: number, top: number) => box(x - line / 2, top, line, floorY - top)
  // The cup the bar sits in, just under it on the post.
  const hook = (x: number, outward: number) => box(Math.min(x, x + outward), shaft.y + shaft.height, Math.abs(outward), Math.max(1, h * 0.035), 0.4)
  const groundLine = () => box(margin, floorY - 0.8, w - 2 * margin, 0.8, 0.4)

  switch (layout.setting) {
    case 'floor':
      box(margin, floorY, w - 2 * margin, h - margin - floorY, 0.8)
      box(w * 0.3, floorY - 0.6, w * 0.4, 0.6, 0.3)
      break
    case 'bench': {
      groundLine()
      for (const x of [w / 2 - w * 0.13, w / 2 + w * 0.13]) {
        post(x, barY - h * 0.1)
        hook(x, (x < w / 2 ? -1 : 1) * w * 0.035)
      }
      // The bench seen end-on: pad, upright and foot.
      const padHeight = Math.max(2.4, h * 0.085)
      const padTop = h * 0.7
      box(w / 2 - w * 0.1, padTop, w * 0.2, padHeight, padHeight / 2.5)
      box(w / 2 - line / 2, padTop + padHeight, line, floorY - padTop - padHeight)
      box(w / 2 - w * 0.08, floorY - line, w * 0.16, line, 0.5)
      break
    }
    case 'squatRack': {
      groundLine()
      const left = w / 2 - w * 0.15
      const right = w / 2 + w * 0.15
      for (const x of [left, right]) {
        post(x, margin)
        hook(x, (x < w / 2 ? 1 : -1) * w * 0.035)
      }
      // A closed frame: top crossmember and base.
      box(left - line / 2, margin, right - left + line, line)
      box(left - line / 2, floorY - line, right - left + line, line)
      break
    }
    case 'pressRack':
      groundLine()
      for (const x of [w / 2 - w * 0.15, w / 2 + w * 0.15]) {
        post(x, barY - h * 0.16)
        hook(x, (x < w / 2 ? 1 : -1) * w * 0.035)
        box(x - w * 0.05, floorY - line, w * 0.1, line, 0.5)
      }
      break
  }
  return shapes
}
