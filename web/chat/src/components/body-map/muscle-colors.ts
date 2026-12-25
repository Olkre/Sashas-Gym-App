/** The yellow-to-green heat scale used by SGym's native and web body maps. */
const PALETTE = [
  [255, 250, 112],
  [255, 218, 28],
  [199, 227, 0],
  [125, 214, 64],
  [87, 173, 31],
  [56, 144, 0],
] as const

export function muscleHeatColor(percent: number) {
  if (percent <= 0) return "var(--viz-gap)"
  const position = Math.min(1, percent / 100) * (PALETTE.length - 1)
  const index = Math.min(Math.floor(position), PALETTE.length - 2)
  const fraction = position - index
  const from = PALETTE[index]
  const to = PALETTE[index + 1]
  return `rgb(${from.map((channel, i) => Math.round(channel + (to[i] - channel) * fraction)).join(", ")})`
}
