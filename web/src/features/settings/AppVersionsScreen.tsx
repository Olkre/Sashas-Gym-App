import { useMemo, useState } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Page, Loading, Empty } from '../../app/DetailPage'
import { appHref } from '../../app-paths'
import { Card } from '../../components/ui/card'

type Platform = 'ios' | 'android' | 'web'
type AppName = 'fastgym' | 'ios-legacy' | 'android' | 'web'

type Overview = {
  generatedAt: number
  totalUsers: number
  trackedUsers: number
  unknownUsers: number
  truncated: boolean
  summary: Array<{ platform: Platform; app: AppName; appVersion: string; users: number; lastSeenAt: number }>
  platforms: Array<{ platform: Platform; users: number }>
  rows: Array<{
    userId: string
    name: string | null
    email: string | null
    platform: Platform | null
    app: AppName | null
    appVersion: string | null
    buildNumber: string | null
    osVersion: string | null
    lastSeenAt: number | null
    joinedAt: number
  }>
}

const PLATFORM_LABELS: Record<Platform, string> = { ios: 'iOS', android: 'Android', web: 'Web' }
const APP_LABELS: Record<AppName, string> = { fastgym: 'Fast Gym', 'ios-legacy': 'SGym 2 (legacy)', android: 'Android', web: 'Web' }
const UNKNOWN_VERSION_LABEL = 'unknown / pre-tracking'

const timeFormat = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' })

function formatLastSeen(timestamp: number | null) {
  return timestamp == null ? '—' : timeFormat.format(timestamp)
}

function Stat({ label, value }: { label: string; value: number }) {
  return <Card className="gap-1 px-4 py-3">
    <span className="text-xs text-muted-foreground">{label}</span>
    <span className="text-2xl font-semibold tabular-nums tracking-tight">{value}</span>
  </Card>
}

function OverviewTables({ overview }: { overview: Overview }) {
  const [search, setSearch] = useState('')
  const rows = useMemo(() => {
    const needle = search.trim().toLowerCase()
    if (!needle) return overview.rows
    return overview.rows.filter(row => [row.name, row.email, row.platform, row.appVersion, row.osVersion].some(value => value?.toLowerCase().includes(needle)))
  }, [overview.rows, search])

  return <div className="grid gap-6">
    <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
      <Stat label="Users" value={overview.totalUsers} />
      <Stat label="Reporting a version" value={overview.trackedUsers} />
      <Stat label="Unknown / pre-tracking" value={overview.unknownUsers} />
    </div>
    {overview.truncated && <p role="status" className="text-sm text-amber-600">Too many users to read at once. Counts are a lower bound.</p>}

    <section className="grid gap-2">
      <h2 className="px-1 text-sm font-semibold tracking-tight">Users per platform and version</h2>
      <Card className="overflow-x-auto py-1">
        <table className="w-full text-left text-sm">
          <thead className="text-xs text-muted-foreground">
            <tr><th className="px-4 py-2 font-medium">App</th><th className="px-3 py-2 font-medium">Version</th><th className="px-3 py-2 text-right font-medium">Users</th><th className="px-4 py-2 font-medium">Last seen</th></tr>
          </thead>
          <tbody>
            {overview.summary.map(item => <tr key={`${item.app}-${item.appVersion}`} className="border-t border-border/60">
              <td className="px-4 py-2">{PLATFORM_LABELS[item.platform]} · {APP_LABELS[item.app]}</td>
              <td className="px-3 py-2 tabular-nums">{item.appVersion}</td>
              <td className="px-3 py-2 text-right tabular-nums">{item.users}</td>
              <td className="px-4 py-2 text-muted-foreground">{formatLastSeen(item.lastSeenAt)}</td>
            </tr>)}
            {overview.unknownUsers > 0 && <tr className="border-t border-border/60 text-muted-foreground">
              <td className="px-4 py-2">Any</td>
              <td className="px-3 py-2">{UNKNOWN_VERSION_LABEL}</td>
              <td className="px-3 py-2 text-right tabular-nums">{overview.unknownUsers}</td>
              <td className="px-4 py-2">—</td>
            </tr>}
          </tbody>
        </table>
      </Card>
    </section>

    <section className="grid gap-2">
      <div className="flex items-center justify-between gap-3 px-1">
        <h2 className="text-sm font-semibold tracking-tight">All users</h2>
        <input
          type="search"
          aria-label="Filter users"
          placeholder="Filter by name, email, version"
          value={search}
          onChange={event => setSearch(event.target.value)}
          className="h-8 w-56 max-w-full rounded-md border border-border bg-background px-2.5 text-sm"
        />
      </div>
      <Card className="overflow-x-auto py-1">
        <table className="w-full text-left text-sm">
          <thead className="text-xs text-muted-foreground">
            <tr>
              <th className="px-4 py-2 font-medium">User</th><th className="px-3 py-2 font-medium">Platform</th><th className="px-3 py-2 font-medium">Version</th>
              <th className="px-3 py-2 font-medium">Build</th><th className="px-3 py-2 font-medium">OS</th><th className="px-4 py-2 font-medium">Last seen</th>
            </tr>
          </thead>
          <tbody>
            {rows.map(row => <tr key={`${row.userId}-${row.app ?? 'unknown'}`} className="border-t border-border/60">
              <td className="px-4 py-2"><div className="font-medium">{row.name ?? row.email ?? 'Unnamed'}</div>{row.name && row.email && <div className="text-xs text-muted-foreground">{row.email}</div>}</td>
              {row.appVersion == null
                ? <td colSpan={4} className="px-3 py-2 text-muted-foreground">{UNKNOWN_VERSION_LABEL}</td>
                : <>
                  <td className="px-3 py-2">{row.platform ? PLATFORM_LABELS[row.platform] : ''}{row.app ? ` · ${APP_LABELS[row.app]}` : ''}</td>
                  <td className="px-3 py-2 tabular-nums">{row.appVersion}</td>
                  <td className="px-3 py-2 tabular-nums">{row.buildNumber || '—'}</td>
                  <td className="px-3 py-2">{row.osVersion || '—'}</td>
                </>}
              <td className="px-4 py-2 text-muted-foreground">{formatLastSeen(row.lastSeenAt)}</td>
            </tr>)}
            {rows.length === 0 && <tr><td colSpan={6} className="px-4 py-6 text-center text-muted-foreground">No users match.</td></tr>}
          </tbody>
        </table>
      </Card>
    </section>
  </div>
}

/** Owner-only: which app version and platform each user is on. The server refuses everyone else. */
export function AppVersionsPage({ isGuest = false }: { isGuest?: boolean }) {
  const canView = useQuery(anyApi.appVersions.canViewOverview, isGuest ? 'skip' : {}) as boolean | undefined
  const overview = useQuery(anyApi.appVersions.adminOverview, canView ? {} : 'skip') as Overview | undefined

  return <Page title="App versions" back="/settings">
    {isGuest
      ? <Empty title="Sign in required"><a href={appHref('/?signin')}>Sign in</a></Empty>
      : canView === undefined
        ? <Loading />
        : !canView
          ? <Empty title="Not available"><p>This page is only for the SGym owner.</p></Empty>
          : overview === undefined
            ? <Loading />
            : <OverviewTables overview={overview} />}
  </Page>
}
