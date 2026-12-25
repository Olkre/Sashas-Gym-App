import { AppIcon } from '../../components/icons/AppIcon'
import { useState, type ComponentProps } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { CalendarDays, ChevronRight, Flame } from 'lucide-react'
import { appHref } from '../../app-paths'
import { Empty, Page } from '../../app/DetailPage'
import { BarbellIcon } from '../../components/AssistantActivityIcons'
import { BodyMap } from '../../components/BodyMap'
import { Avatar, AvatarFallback, AvatarImage } from '../../components/ui/avatar'
import { cn } from '../../lib/utils'
import { getWeekStart, HomeWeekCalendar } from './HomeWeekCalendarView'

const api = anyApi
const exerciseHref = (id: string) => `/exercises/${encodeURIComponent(id)}`
const date = (value: number) => new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })

type Muscle = NonNullable<ComponentProps<typeof BodyMap>['items']>[number]
type Session = { id: string; title: string | null; startedAt: number; totalSets: number; topCategoryNames: string[]; exercises: { exerciseId: string; exerciseName: string; setCount: number }[] }
type Profile = { userId: string; name: string; email: string | null; imageUrl: string | null; isSelf: boolean; isBlocked: boolean; isPrivate: boolean; isFollowing: boolean; isFollowedBy: boolean; weeklySummary: NonNullable<ComponentProps<typeof HomeWeekCalendar>['summary']>; weeklyMuscleUsage: Muscle[]; recentSessions: Session[] }

const stats = [
  { label: 'This week', icon: CalendarDays },
  { label: 'Day streak', icon: Flame },
  { label: 'Workouts', icon: BarbellIcon },
]

function ProfileTraining({ profile }: { profile?: Profile }) {
  const [selectedWeekStart, setSelectedWeekStart] = useState(getWeekStart)
  const summary = profile?.weeklySummary
  const weekStart = new Date(getWeekStart())
  const weekEnd = new Date(weekStart)
  weekEnd.setDate(weekEnd.getDate() + 7)
  const startTime = weekStart.getTime()
  const endTime = weekEnd.getTime()
  const thisWeek = summary?.sessions.reduce((total, day) => {
    const time = new Date(`${day.date}T00:00:00`).getTime()
    return time >= startTime && time < endTime ? total + day.count : total
  }, 0)
  const values = [thisWeek, summary?.streak, summary?.totalSessions]

  return <>
    <div className="profile-stats" aria-label="Training stats" role="group">
      {stats.map(({ label, icon: Icon }, index) => (
        <div key={label} className="detail-card profile-stat">
          <Icon size={16} aria-hidden="true" />
          <strong>{values[index] ?? <span className="profile-placeholder profile-stat-placeholder" />}</strong>
          <span>{label}</span>
        </div>
      ))}
    </div>
    <HomeWeekCalendar variant="profile" summary={summary} selectedWeekStart={selectedWeekStart} onWeekChange={setSelectedWeekStart} />
    <div className="profile-columns">
      <section className="detail-card profile-muscles">
        <h2>This week’s training</h2>
        {profile
          ? <BodyMap items={profile.weeklyMuscleUsage} caption={profile.weeklyMuscleUsage.length === 0 ? 'No training recorded this week.' : undefined} />
          : <div className="profile-map-placeholder"><span className="profile-placeholder" /><span className="profile-placeholder" /></div>}
      </section>
      <section className="profile-sessions">
        <h2>Recent sessions</h2>
        {profile ? (
          profile.recentSessions.length === 0
            ? <p className="detail-card detail-empty-copy">No sessions recorded yet.</p>
            : profile.recentSessions.map(session => <ProfileSession key={session.id} session={session} />)
        ) : (
          [0, 1, 2].map(row => (
            <div className="detail-card profile-session-row" key={row}>
              <span className="detail-exercise-icon profile-placeholder" />
              <span className="profile-session-copy">
                <span className="profile-placeholder h-4 w-32 max-w-full" />
                <span className="profile-placeholder h-3 w-24 max-w-full" />
              </span>
            </div>
          ))
        )}
      </section>
    </div>
  </>
}

function ProfileSession({ session }: { session: Session }) {
  return <details className="detail-card profile-session">
    <summary className="profile-session-row">
      <span className="detail-exercise-icon"><BarbellIcon size={20} /></span>
      <span className="profile-session-copy">
        <strong>{session.title || session.topCategoryNames.join(', ') || 'Workout'}</strong>
        <small>{session.totalSets} sets · {date(session.startedAt)}</small>
      </span>
      <ChevronRight className="profile-session-chevron" size={17} aria-hidden="true" />
    </summary>
    <div className="profile-session-exercises">
      {session.exercises.map(exercise => (
        <a key={exercise.exerciseId} href={appHref(exerciseHref(exercise.exerciseId))}>
          <span>{exercise.exerciseName}</span><small>{exercise.setCount} sets</small>
        </a>
      ))}
    </div>
  </details>
}

function ProfileSkeleton() {
  return <>
    <span className="sr-only" role="status">Loading profile…</span>
    <div className="community-profile" aria-hidden="true">
      <div className="profile-hero">
        <div className="profile-avatar profile-placeholder" />
        <div className="profile-identity">
          <span className="profile-placeholder h-8 w-44" />
          <span className="profile-placeholder h-4 w-32" />
        </div>
        <span className="profile-placeholder profile-action-placeholder" />
      </div>
      <ProfileTraining />
    </div>
  </>
}

export function CommunityProfileScreen({ userId, isGuest = false }: { userId?: string; isGuest?: boolean }) {
  const me = useQuery(api.users.me, !isGuest && !userId ? {} : 'skip') as { _id: string } | null | undefined
  const id = userId ?? me?._id
  const profile = useQuery(api.home.userProfileOverview, !isGuest && id ? { userId: id, days: 180, recentSessionsLimit: 10, timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone } : 'skip') as Profile | null | undefined
  const ranks = useQuery(api.home.leaderboard, !isGuest && id ? {} : 'skip') as { userId: string; rank: number | null }[] | undefined
  const follow = useMutation(api.users.followUser)
  const unfollow = useMutation(api.users.unfollowUser)
  const block = useMutation(api.users.blockUser)
  const unblock = useMutation(api.users.unblockUser)
  const [busy, setBusy] = useState(false)
  const [confirmBlock, setConfirmBlock] = useState(false)
  const [error, setError] = useState('')
  const rank = ranks?.find(entry => entry.userId === id)?.rank

  async function update(action: 'follow' | 'block') {
    if (!profile || busy) return
    setBusy(true)
    setError('')
    try {
      if (action === 'follow') await (profile.isFollowing ? unfollow : follow)({ userId: profile.userId })
      else await (profile.isBlocked ? unblock : block)({ userId: profile.userId })
      setConfirmBlock(false)
    } catch {
      setError('Could not update this profile. Please try again.')
    } finally {
      setBusy(false)
    }
  }

  if (isGuest) return <Page title="Profile"><Empty title="Sign in to view profiles"><p>See athletes’ training and stay connected.</p><a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>Sign in</a></Empty></Page>
  if (profile === null || (!userId && me === null)) return <Page title="Profile"><Empty title="Profile unavailable"><a href={appHref('/leaderboard')}>View leaderboard</a></Empty></Page>
  if (profile === undefined) return <Page title="Profile"><ProfileSkeleton /></Page>

  const initials = profile.name.trim().split(/\s+/).slice(0, 2).map(part => part[0]).join('').toUpperCase() || 'M'
  const subtitle = profile.email || (!profile.isBlocked && profile.isFollowedBy
    ? profile.isFollowing ? 'Friends' : 'Follows you'
    : null)

  return <Page title="Profile">
    <div className="community-profile">
      <section className="profile-hero">
        <div className="profile-portrait">
          <Avatar className="profile-avatar" aria-hidden="true">
            {profile.imageUrl && <AvatarImage src={profile.imageUrl} alt="" />}
            <AvatarFallback>{initials}</AvatarFallback>
          </Avatar>
          {rank != null && <a href={appHref('/leaderboard')} className="profile-rank" aria-label={`Rank ${rank}, view leaderboard`}><AppIcon name="trophy" size={13} />#{rank}</a>}
        </div>
        <div className="profile-identity">
          <h1>{profile.name}</h1>
          {subtitle && <p>{subtitle}</p>}
        </div>
        {profile.isSelf && <a className="detail-button is-secondary profile-action" href={appHref('/settings')}><AppIcon name="settings" size={16} />Account settings</a>}
        {!profile.isSelf && !profile.isBlocked && (
          <button className={cn('detail-button profile-action', profile.isFollowing && 'is-secondary')} disabled={busy} onClick={() => void update('follow')}>
            {!profile.isFollowing && <AppIcon name="personAdd" size={16} />}
            {busy ? 'Updating…' : profile.isFollowing ? 'Following' : profile.isFollowedBy ? 'Follow back' : 'Follow'}
          </button>
        )}
      </section>
      {profile.isBlocked
        ? <div className="detail-card"><Empty title="Blocked"><p>You will not see each other in community activity.</p></Empty></div>
        : profile.isPrivate && !profile.isSelf
          ? <div className="detail-card"><Empty title="Private profile"><p>This athlete’s training is private.</p></Empty></div>
          : <ProfileTraining key={profile.userId} profile={profile} />}
      {!profile.isSelf && <div className="profile-block">
        {confirmBlock ? (
          <div className="detail-card" role="group" aria-label="Confirm block">
            <strong>Block {profile.name}?</strong>
            <p>You will not see each other in community activity.</p>
            <div className="detail-action-row">
              <button className="detail-button is-danger" disabled={busy} onClick={() => void update('block')}>Block user</button>
              <button className="detail-button is-secondary" disabled={busy} onClick={() => setConfirmBlock(false)}>Cancel</button>
            </div>
          </div>
        ) : (
          <button className="detail-button is-danger is-secondary" disabled={busy} onClick={() => profile.isBlocked ? void update('block') : setConfirmBlock(true)}>
            {profile.isBlocked ? 'Unblock user' : 'Block user'}
          </button>
        )}
      </div>}
      {error && <p className="detail-error" role="alert">{error}</p>}
    </div>
  </Page>
}
