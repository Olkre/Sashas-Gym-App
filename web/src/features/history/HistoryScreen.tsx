import { useMemo, useState } from 'react'
import { usePaginatedQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { appHref } from '../../app-paths'
import { ExerciseIconTile, sessionSetTint } from '../../components/ExerciseIcon'
import { AppIcon } from '../../components/icons/AppIcon'
import { Button } from '../../components/ui/button'
import { SessionsColorIcon } from '../../app/sidebar-icons'
import { TabEmpty, TabSearch } from '../../app/TabPage'
import { LibraryFooter, LibraryPage, LibraryRow } from './LibraryPage'
import { usePendingDeletedSessionId } from './SessionDeletionSnackbar'

type SessionExercise = { exerciseName: string; exerciseType?: string; icon?: string | null; setCount?: number }
type Session = { id: string; title: string | null; startedAt: number; totalSets: number; exercises: SessionExercise[] }

const relativeFormat = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto', style: 'short' })

/** iOS `RecentSessionRowView.when`: "2 days ago" within four weeks, otherwise the date. */
function whenLabel(timestamp: number) {
  const hours = (Date.now() - timestamp) / 3_600_000
  if (hours >= 28 * 24) return new Date(timestamp).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
  const label = hours < 1 ? relativeFormat.format(-Math.max(0, Math.floor(hours * 60)), 'minute')
    : hours < 24 ? relativeFormat.format(-Math.floor(hours), 'hour')
      : hours < 7 * 24 ? relativeFormat.format(-Math.floor(hours / 24), 'day')
        : relativeFormat.format(-Math.floor(hours / 24 / 7), 'week')
  return label.replaceAll('.', '')
}

function sessionTitle(session: Session) {
  return session.title || session.exercises.slice(0, 2).map(e => e.exerciseName).join(', ') || 'Workout'
}

/** The exercise with the most sets stands for the workout. */
function mainExercise(session: Session) {
  return session.exercises.reduce<SessionExercise | null>((best, item) => best == null || (item.setCount ?? 0) > (best.setCount ?? 0) ? item : best, null)
}

export function SessionsPage({ isGuest = false }: { isGuest?: boolean }) {
  const history = usePaginatedQuery(anyApi.sessions.listMineSummaries, isGuest ? 'skip' : {}, { initialNumItems: 20 })
  const pendingDeletedId = usePendingDeletedSessionId()
  const [searching, setSearching] = useState(false)
  const [search, setSearch] = useState('')
  const query = search.trim().toLowerCase()
  const matches = useMemo(() => (history.results as Session[]).filter(s => s.id !== pendingDeletedId && [s.title, ...s.exercises.map(e => e.exerciseName), new Date(s.startedAt).toLocaleDateString(), new Date(s.startedAt).toLocaleDateString(undefined, { month: 'long' })].join(' ').toLowerCase().includes(query)), [history.results, query, pendingDeletedId])

  if (isGuest) return <LibraryPage selected="history">
    <TabEmpty icon={<SessionsColorIcon />} title="Your training history"><p>Sign in to see your workouts from every device.</p><Button size="lg" className="rounded-full" render={<a href={appHref('/sessions?signin=1')} />} nativeButton={false}>Sign in to train</Button></TabEmpty>
  </LibraryPage>

  return <LibraryPage selected="history" actions={<button type="button" className="app-glass-circle" aria-label={searching ? 'Close search' : 'Search workouts'} aria-expanded={searching} onClick={() => { setSearching(!searching); setSearch('') }}>
    <AppIcon name={searching ? 'sfXmark' : 'sfSearch'} size={19} />
  </button>}>
    {searching && <div className="library-search tab-toolbar"><TabSearch autoFocus label="Search workouts" placeholder="Titles, exercises or dates" value={search} onChange={setSearch} /></div>}
    <ul className="library-list">{matches.map((session) => {
      const main = mainExercise(session)
      const tint = sessionSetTint(session.totalSets)
      return <LibraryRow
        key={session.id}
        href={`/sessions/${encodeURIComponent(session.id)}`}
        leading={<ExerciseIconTile plain className="library-row-icon" color={tint} exercise={main ? { name: main.exerciseName, icon: main.icon, exerciseType: main.exerciseType } : null} />}
        title={sessionTitle(session)}
        subtitle={`${session.totalSets} ${session.totalSets === 1 ? 'set' : 'sets'}  ·  ${whenLabel(session.startedAt)}`}
      />
    })}</ul>
    <LibraryFooter status={history.status} count={matches.length} empty={query ? 'No matching workouts' : 'No completed workouts yet'} loadMore={() => history.loadMore(20)} />
  </LibraryPage>
}
