export type AppVersionReport = {
  platform: 'web'
  app: 'web'
  appVersion: string
  buildNumber: string
  osVersion: string
}

const STORAGE_KEY = 'sgym-app-version-report'
const RETRY_MS = 2 * 60 * 1000
let lastAttempt: StoredReport | undefined
const reportsInFlight = new Set<string>()
/** Matches the server: an unchanged build is re-reported once a day. */
export const REPORT_INTERVAL_MS = 24 * 60 * 60 * 1000

type StoredReport = { signature: string; at: number }

const BROWSERS: Array<[string, RegExp]> = [
  ['Edge', /Edg\/(\d+)/],
  ['Chrome', /(?:Chrome|CriOS)\/(\d+)/],
  ['Firefox', /(?:Firefox|FxiOS)\/(\d+)/],
  ['Safari', /Version\/(\d+).*Safari/],
]

const SYSTEMS: Array<[string, RegExp]> = [
  ['iOS', /iPhone|iPad|iPod/],
  ['Android', /Android/],
  ['macOS', /Mac OS X/],
  ['Windows', /Windows/],
  ['ChromeOS', /CrOS/],
  ['Linux', /Linux/],
]

/** "Chrome 131 on macOS", short enough for the 64-character server limit. */
export function describeBrowser(userAgent: string): string {
  const browser = BROWSERS.flatMap(([name, pattern]) => {
    const major = pattern.exec(userAgent)?.[1]
    return major ? [`${name} ${major}`] : []
  })[0] ?? 'Browser'
  const system = SYSTEMS.find(([, pattern]) => pattern.test(userAgent))?.[0] ?? 'Unknown OS'
  return `${browser} on ${system}`
}

export function currentReport(userAgent = navigator.userAgent): AppVersionReport {
  return { platform: 'web', app: 'web', appVersion: __APP_VERSION__, buildNumber: __APP_BUILD__, osVersion: describeBrowser(userAgent) }
}

export function reportSignature(userId: string, report: AppVersionReport) {
  return [userId, report.app, report.appVersion, report.buildNumber, report.osVersion].join('|')
}

/** Report again only for a new account, a new build, or after a day. */
export function reportIsDue(stored: StoredReport | null, signature: string, now: number) {
  return !stored || stored.signature !== signature || now - stored.at >= REPORT_INTERVAL_MS || now < stored.at
}

function readStored(storage: Pick<Storage, 'getItem'>): StoredReport | null {
  try {
    const parsed = JSON.parse(storage.getItem(STORAGE_KEY) ?? 'null') as Partial<StoredReport> | null
    return parsed && typeof parsed.signature === 'string' && typeof parsed.at === 'number' ? { signature: parsed.signature, at: parsed.at } : null
  } catch {
    return null
  }
}

/**
 * Tells Convex which build this browser runs, when the user signs in or the
 * tab returns to the foreground. Failed reports back off before retrying.
 */
export async function reportAppVersionIfDue(
  userId: string,
  send: (report: AppVersionReport) => Promise<unknown>,
  options: { storage?: Pick<Storage, 'getItem' | 'setItem'>; now?: number; report?: AppVersionReport } = {},
) {
  const storage = options.storage ?? window.localStorage
  const now = options.now ?? Date.now()
  const report = options.report ?? currentReport()
  const signature = reportSignature(userId, report)
  if (!reportIsDue(readStored(storage), signature, now)) return false
  if (reportsInFlight.has(signature) || (
    lastAttempt?.signature === signature && now >= lastAttempt.at && now - lastAttempt.at < RETRY_MS
  )) return false
  lastAttempt = { signature, at: now }
  reportsInFlight.add(signature)
  try {
    await send(report)
    storage.setItem(STORAGE_KEY, JSON.stringify({ signature, at: now }))
    return true
  } catch {
    return false
  } finally {
    reportsInFlight.delete(signature)
  }
}
