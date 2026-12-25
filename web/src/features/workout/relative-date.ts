const UNITS = [['year', 365], ['month', 30.44], ['week', 7], ['day', 1]] as const

/** "6 days ago", "1 week ago": iOS's RelativeDateTimeFormatter in full style, which counts whole units only. */
export function relativeDate(date: Date, now = Date.now()) {
  const format = new Intl.RelativeTimeFormat(undefined, { numeric: 'always' })
  const minutes = Math.max(0, (now - date.getTime()) / 60_000)
  const days = minutes / 1440
  for (const [unit, length] of UNITS) if (days >= length) return format.format(-Math.floor(days / length), unit)
  if (minutes >= 60) return format.format(-Math.floor(minutes / 60), 'hour')
  return format.format(-Math.floor(minutes), 'minute')
}
