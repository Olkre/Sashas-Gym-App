/** IANA zones retain daylight-saving rules; never fall back to a fixed EST offset. */
export const DEFAULT_COACH_TIME_ZONE = "America/New_York";

export function resolveCoachTimeZone(value: unknown, fallback = DEFAULT_COACH_TIME_ZONE): string {
  for (const candidate of [value, fallback]) {
    if (typeof candidate !== "string" || !candidate.trim()) continue;
    try {
      return new Intl.DateTimeFormat("en-US", { timeZone: candidate.trim() }).resolvedOptions().timeZone;
    } catch { /* Older clients and unsupported device identifiers use Eastern time. */ }
  }
  return DEFAULT_COACH_TIME_ZONE;
}

export function coachLocalClock(timeZone: string, now = new Date()): string {
  return new Intl.DateTimeFormat("en-US", {
    timeZone: resolveCoachTimeZone(timeZone), dateStyle: "full", timeStyle: "long", hourCycle: "h23",
  }).format(now);
}

/** Resolve model-supplied wall-clock timestamps without accidentally treating them as UTC. */
export function normalizeCoachTimestamp(value: string, timeZone: string): string {
  if (/(?:Z|[+-]\d{2}:\d{2})$/i.test(value)) return value;
  const match = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})(?::(\d{2})(\.\d{1,3})?)?$/.exec(value);
  if (!match) throw new Error("Use a full ISO date and time with an explicit UTC offset or Z.");
  const wallClock = `${match[1]}T${match[2]}:${match[3] ?? "00"}`;
  const wallMs = Date.parse(`${wallClock}${match[4] ?? ""}Z`);
  if (!Number.isFinite(wallMs)) throw new Error("Invalid local date/time.");
  const zone = resolveCoachTimeZone(timeZone);
  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
  });
  const localTime = (ms: number) => {
    const parts = Object.fromEntries(formatter.formatToParts(ms).map((part) => [part.type, part.value]));
    return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}:${parts.second}`;
  };
  // Sample both sides of a DST change, then retain only exact wall-clock matches.
  const offsets = new Set([-36, 0, 36].map((hours) => {
    const sample = wallMs + hours * 3600000;
    return Date.parse(`${localTime(sample)}Z`) - Math.floor(sample / 1000) * 1000;
  }));
  const candidates = [...offsets].map((offset) => wallMs - offset).filter((instant) => localTime(instant) === wallClock);
  if (candidates.length !== 1) throw new Error(`Local time ${value} is ${candidates.length ? "ambiguous" : "invalid or skipped by daylight saving"} in ${zone}. Use an explicit UTC offset for the intended time.`);
  return new Date(candidates[0]).toISOString();
}
