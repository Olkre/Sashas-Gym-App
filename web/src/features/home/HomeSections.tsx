import { Component, useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import {
  RoundedDrawer,
  RoundedDrawerBody,
  RoundedDrawerClose,
  RoundedDrawerContent,
  RoundedDrawerTitle,
} from 'rounded-drawer'
import { useAuthActions } from '@convex-dev/auth/react'
import { useConvex, useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Check, ChevronRight, Flame, Gauge, LayoutDashboard, LogOut, Plus, Send, Sparkles, Users, X } from 'lucide-react'
import { appHref, appPathname } from '../../app-paths'
import { BarbellIcon } from '../../components/AssistantActivityIcons'
import { BodyMap } from '../../components/BodyMap'
import { ExerciseIconBadge, ExerciseIconTile, sessionSetTint } from '../../components/ExerciseIcon'
import { Button } from '../../components/ui/button'

const api = anyApi

export type TargetItem = { id: string; name: string; currentSets: number; targetSets: number; lastTrainedAt: number | null }
export type GoalItem = { categoryId: string; name: string; description: string; targetSets: number }
export type MuscleItem = { id: string; name: string; sets: number; activationWeightedSets: number; exercises: Array<{ name: string; sets: number }> }
export type FeedItem = { id: string; userId: string; userName: string; userEmail: string | null; userImageUrl: string | null; startedAt: number; exercisesCount: number; setsCount: number; streak: number }
export type SessionItem = { id: string; title: string | null; startedAt: number; totalSets: number; topCategoryNames: string[]; exercises: Array<{ exerciseName: string; setCount?: number; icon?: string | null; exerciseType?: string }> }
export type ExerciseItem = { id: string; name: string; lastUsedAt: number; icon?: string | null; exerciseType?: string }
type SessionExercise = SessionItem['exercises'][number]

type AIWeeklyUsage = {
  periodStart: number
  inputTokens: number
  outputTokens: number
  usedTokens: number
  requestCount: number
  weeklyLimit: number
  remainingTokens: number
}

function calendarDaysAgo(timestamp: number) {
  const today = new Date().setHours(0, 0, 0, 0)
  const day = new Date(timestamp).setHours(0, 0, 0, 0)
  return Math.max(0, Math.round((today - day) / 86400000))
}

function formatRelativeDate(timestamp: number) {
  const days = calendarDaysAgo(timestamp)
  if (days === 0) return 'Today'
  if (days === 1) return 'Yesterday'
  if (days < 7) return `${days} days ago`
  return new Date(timestamp).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

function getInitials(name?: string | null, email?: string | null) {
  const value = name?.trim() || email?.split('@')[0] || 'Member'
  return value.split(/\s+/).slice(0, 2).map((part) => part[0]).join('').toUpperCase()
}

export function getProfileImageUrl(user: Record<string, unknown> | null | undefined) {
  if (!user) return null
  const candidateKeys = ['image', 'picture', 'avatarUrl', 'imageUrl', 'profileImageUrl'] as const
  for (const key of candidateKeys) {
    const value = user[key]
    if (typeof value === 'string' && value.trim()) return value.trim()
  }
  return null
}

function AiUsageDialogContent() {
  const usage = useQuery(api.aiUsage.myWeeklyUsage, {}) as AIWeeklyUsage | undefined
  if (!usage) return <p className="ai-usage-loading" role="status">Loading weekly usage…</p>

  const week = new Date(usage.periodStart).toLocaleDateString(undefined, { month: 'short', day: 'numeric', timeZone: 'UTC' })
  const progress = Math.min(100, (usage.usedTokens / usage.weeklyLimit) * 100)

  return (
    <>
      <p className="ai-usage-month">Week of {week}</p>
      <div className="ai-usage-totals">
        <div><span>Used</span><strong>{usage.usedTokens.toLocaleString()}</strong><small>tokens</small></div>
        <div><span>Left</span><strong>{usage.remainingTokens.toLocaleString()}</strong><small>tokens</small></div>
      </div>
      <div className="ai-usage-meter" role="progressbar" aria-label="Weekly token limit used" aria-valuemin={0} aria-valuemax={usage.weeklyLimit} aria-valuenow={Math.min(usage.usedTokens, usage.weeklyLimit)}>
        <span style={{ width: `${progress}%` }} />
      </div>
      <div className="ai-usage-breakdown">
        <div><span>Input</span><strong>{usage.inputTokens.toLocaleString()}</strong></div>
        <div><span>Output</span><strong>{usage.outputTokens.toLocaleString()}</strong></div>
        <div><span>Model calls</span><strong>{usage.requestCount.toLocaleString()}</strong></div>
      </div>
      <p className="ai-usage-note">Usage resets every Monday at 00:00 UTC. Weekly limit: {usage.weeklyLimit.toLocaleString()} tokens.</p>
    </>
  )
}

class AiUsageErrorBoundary extends Component<{ children: ReactNode }, { error: Error | null }> {
  state: { error: Error | null } = { error: null }

  static getDerivedStateFromError(error: Error) {
    return { error }
  }

  componentDidCatch(error: Error, info: React.ErrorInfo) {
    console.error('AI usage panel failed to render', error, info.componentStack)
  }

  render() {
    if (this.state.error) {
      return (
        <div className="ai-usage-error" role="alert">
          <p>Weekly usage couldn’t load. {this.state.error.message}</p>
          <button type="button" onClick={() => this.setState({ error: null })}>Try again</button>
        </div>
      )
    }
    return this.props.children
  }
}

export function AiUsageDialog({ onClose }: { onClose: () => void }) {
  return (
    <RoundedDrawer open onOpenChange={(nextOpen) => { if (!nextOpen) onClose() }}>
      <RoundedDrawerContent className="mx-auto flex w-full max-w-lg flex-col text-left">
        <header className="ai-usage-header">
          <div>
            <p className="eyebrow">SGym Coach</p>
            <RoundedDrawerTitle id="ai-usage-title">AI usage</RoundedDrawerTitle>
          </div>
          <RoundedDrawerClose className="icon-button" aria-label="Close AI usage"><X size={18} /></RoundedDrawerClose>
        </header>
        <RoundedDrawerBody className="flex-1 overflow-y-auto text-left">
          <AiUsageErrorBoundary>
            <AiUsageDialogContent />
          </AiUsageErrorBoundary>
        </RoundedDrawerBody>
      </RoundedDrawerContent>
    </RoundedDrawer>
  )
}

export function ProfileAvatar({ name, email, imageUrl, showUsage = true }: { name?: string | null; email?: string | null; imageUrl?: string | null; showUsage?: boolean }) {
  const [failedImageUrl, setFailedImageUrl] = useState<string | null>(null)
  const [open, setOpen] = useState(false)
  const [usageOpen, setUsageOpen] = useState(false)
  const menuRef = useRef<HTMLDivElement>(null)
  const { signOut } = useAuthActions()

  const normalizedImageUrl = imageUrl?.trim() ?? ''
  const shouldRenderImage = Boolean(normalizedImageUrl) && failedImageUrl !== normalizedImageUrl

  useEffect(() => {
    if (!open) return
    const handlePointerDown = (event: PointerEvent) => {
      if (!menuRef.current?.contains(event.target as Node)) setOpen(false)
    }
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setOpen(false)
    }
    document.addEventListener('pointerdown', handlePointerDown)
    document.addEventListener('keydown', handleKeyDown)
    return () => {
      document.removeEventListener('pointerdown', handlePointerDown)
      document.removeEventListener('keydown', handleKeyDown)
    }
  }, [open])

  return (
    <div className="profile-menu-container" ref={menuRef}>
      <button
        type="button"
        className={`top-avatar profile-avatar-trigger ${open ? 'is-active' : ''}`}
        aria-label={`${name || email || 'User'} account menu`}
        aria-expanded={open}
        aria-haspopup="menu"
        onClick={() => setOpen((prev) => !prev)}
      >
        {shouldRenderImage ? <img src={normalizedImageUrl} alt="" onError={() => setFailedImageUrl(normalizedImageUrl)} /> : getInitials(name, email)}
      </button>

      {open && (
        <div className="profile-menu-dropdown" role="menu" aria-label="Account options">
          <div className="profile-menu-header">
            <span className="profile-menu-name">{name || 'Athlete'}</span>
            {email && <span className="profile-menu-email">{email}</span>}
          </div>

          <div className="profile-menu-divider" />

          <a
            href={appHref('/dashboard')}
            className="profile-menu-item"
            role="menuitem"
            onClick={(e) => {
              setOpen(false)
              if (appPathname(window.location.pathname) === '/dashboard') {
                e.preventDefault()
                window.scrollTo({ top: 0, behavior: 'smooth' })
              }
            }}
          >
            <LayoutDashboard size={15} aria-hidden="true" />
            <span>Dashboard</span>
          </a>

          {showUsage && <a href={appHref('/settings')} className="profile-menu-item" role="menuitem" onClick={() => setOpen(false)}><Gauge size={15} /><span>Settings</span></a>}
          <a href={appHref('/labs/agents')} className="profile-menu-item" role="menuitem" onClick={() => setOpen(false)}><Sparkles size={15} /><span>Compare agents</span></a>
          {showUsage && <a href={appHref('/profile')} className="profile-menu-item" role="menuitem" onClick={() => setOpen(false)}><Users size={15} /><span>My profile</span></a>}
          <a href={appHref('/exercises')} className="profile-menu-item" role="menuitem" onClick={() => setOpen(false)}><BarbellIcon size={15} /><span>Exercises</span></a>
          {appPathname(window.location.pathname) === '/dashboard' && (
            <a href={appHref('/')} className="profile-menu-item" role="menuitem" onClick={() => setOpen(false)}>
              <Sparkles size={15} aria-hidden="true" />
              <span>AI Coach</span>
            </a>
          )}

          {showUsage && (
            <button
              type="button"
              className="profile-menu-item"
              role="menuitem"
              onClick={() => {
                setOpen(false)
                setUsageOpen(true)
              }}
            >
              <Gauge size={15} aria-hidden="true" />
              <span>AI usage</span>
            </button>
          )}

          <div className="profile-menu-divider" />

          <button
            type="button"
            className="profile-menu-item profile-menu-logout"
            role="menuitem"
            onClick={() => {
              setOpen(false)
              void signOut()
            }}
          >
            <LogOut size={15} aria-hidden="true" />
            <span>Log out</span>
          </button>
        </div>
      )}
      {usageOpen && <AiUsageDialog onClose={() => setUsageOpen(false)} />}
    </div>
  )
}


/** iOS `HomeSectionHeader`: a headline with glass capsule actions on the right. */
export function HomeSectionHeader({ title, children, id }: { title: string; children?: ReactNode; id?: string }) {
  return <div className="hm-section-header">
    <h2 className="hm-section-title" id={id}>{title}</h2>
    {children && <div className="hm-section-actions">{children}</div>}
  </div>
}

/** Staggers a list's items in with BlurReveal the first time they appear. */
function revealStyle(index: number) {
  return { '--i': index } as CSSProperties
}

/** iOS `WeeklyProgress.lastTrainedText(compact:)` plus the "4w+" fallback. */
function lastTrainedText(timestamp: number | null) {
  if (!timestamp) return '4w+ ago'
  const days = calendarDaysAgo(timestamp)
  if (days === 0) return 'Today'
  if (days === 1) return 'Yesterday'
  return days >= 14 ? `${Math.floor(days / 7)}w ago` : `${days}d ago`
}

/** iOS `WeeklyProgress.progressColor`. */
function progressColor(item: TargetItem) {
  const ratio = item.targetSets > 0 ? item.currentSets / item.targetSets : 0
  if (ratio >= 1) return 'var(--hm-system-green)'
  if (ratio < 0.33) return 'var(--hm-orange)'
  if (ratio < 0.55) return 'var(--hm-purple)'
  if (ratio < 0.8) return 'var(--hm-blue)'
  return 'var(--hm-cyan)'
}

/** Up to 24 segments; completed ones fill in with tinted glass, the last three a little darker. */
function SegmentBar({ item }: { item: TargetItem }) {
  const segments = Math.min(24, Math.max(1, item.targetSets))
  const filled = item.targetSets > 0 ? Math.min(segments, Math.max(0, (item.currentSets / item.targetSets) * segments)) : 0
  const color = progressColor(item)
  const gap = segments > 16 ? 1.5 : 2
  return <div className="hm-bar" style={{ gap }} role="img" aria-label={`${item.name}: ${item.currentSets} of ${item.targetSets} sets`}>
    {Array.from({ length: segments }, (_, index) => {
      const fill = Math.max(0, Math.min(1, filled - index))
      const shade = ({ 3: 15, 2: 25, 1: 35 } as Record<number, number>)[Math.floor(filled) - index] ?? 0
      const outer = 8, inner = segments > 16 ? 2 : 5
      const left = index === 0 ? outer : inner, right = index === segments - 1 ? outer : inner
      return <span key={index} className="hm-seg" style={{ borderRadius: `${left}px ${right}px ${right}px ${left}px` }}>
        {fill > 0 && <i style={{ '--fill': fill, '--i': index, '--seg': shade ? `color-mix(in srgb, ${color} ${100 - shade * 0.6}%, #000)` : color } as CSSProperties} />}
      </span>
    })}
  </div>
}

export function WeeklyTargetSection({ items, isGuest = false }: { items: TargetItem[] | undefined; isGuest?: boolean }) {
  const goals = useQuery(api.goals.muscleGoals, isGuest ? 'skip' : {})
  const setMuscleGoals = useMutation(api.goals.setMuscleGoals)
  const [isCustomizing, setIsCustomizing] = useState(false)
  const [draftGoals, setDraftGoals] = useState<GoalItem[]>([])
  const [savingGoals, setSavingGoals] = useState(false)
  const [goalError, setGoalError] = useState('')

  const categories = useMemo(() => (items ?? []).filter((item) => item.id !== 'all'), [items])
  const allItem = useMemo<TargetItem>(() => categories.reduce((summary, item) => ({
    ...summary,
    currentSets: summary.currentSets + item.currentSets,
    targetSets: summary.targetSets + item.targetSets,
    lastTrainedAt: item.lastTrainedAt == null ? summary.lastTrainedAt : Math.max(summary.lastTrainedAt ?? 0, item.lastTrainedAt),
  }), { id: 'all', name: 'All', currentSets: 0, targetSets: 0, lastTrainedAt: null }), [categories])

  function openCustomize() {
    setDraftGoals((goals ?? []).map((goal: GoalItem) => ({ ...goal })))
    setGoalError('')
    setIsCustomizing(true)
  }

  async function saveGoals() {
    setSavingGoals(true)
    setGoalError('')
    try {
      await setMuscleGoals({ goals: draftGoals.map((goal) => ({ categoryId: goal.categoryId, targetSets: goal.targetSets })) })
      setIsCustomizing(false)
    } catch (error) {
      setGoalError(error instanceof Error ? error.message : 'Could not update targets.')
    } finally {
      setSavingGoals(false)
    }
  }

  if (items === undefined) return null
  const tiles = categories.length ? [...categories, allItem] : []
  return <section className="hm-section" aria-labelledby="hm-targets-title">
    <HomeSectionHeader id="hm-targets-title" title="This week’s target">
      {!isGuest && <button type="button" className="hm-glass-btn" onClick={openCustomize}>Edit</button>}
    </HomeSectionHeader>
    {tiles.length === 0
      ? <p className="hm-message">Set weekly targets to track your training across each muscle group.</p>
      : <ul className="hm-targets">{tiles.map((item, index) => <li key={String(item.id)} className="hm-target hm-reveal" style={revealStyle(index)}>
        <div className="hm-target-head">
          <span className="hm-target-name">{item.name}</span>
          <span className="hm-target-ago">{lastTrainedText(item.lastTrainedAt)}</span>
          <span className="hm-target-count"><b>{item.currentSets}</b>/{item.targetSets}</span>
        </div>
        <SegmentBar item={item} />
      </li>)}</ul>}
    <RoundedDrawer open={isCustomizing} onOpenChange={setIsCustomizing}>
      <RoundedDrawerContent className="mx-auto flex w-full max-w-lg flex-col gap-3 text-left">
        <div className="target-modal-header">
          <div>
            <p className="eyebrow">Weekly set targets</p>
            <RoundedDrawerTitle id="target-modal-title">Customize targets</RoundedDrawerTitle>
          </div>
          <RoundedDrawerClose className="icon-button" aria-label="Close">×</RoundedDrawerClose>
        </div>
        <RoundedDrawerBody className="flex-1 overflow-y-auto text-left">
          <div className="goal-list">{draftGoals.map((goal, index) => <label className="goal-row" key={String(goal.categoryId)}><span><strong>{goal.name}</strong>{goal.description && <small>{goal.description}</small>}</span><input type="number" min="0" max="1000" value={goal.targetSets} onChange={(event) => setDraftGoals((current) => current.map((item, itemIndex) => itemIndex === index ? { ...item, targetSets: Math.max(0, Number(event.target.value)) } : item))} /></label>)}</div>
          {goalError && <p className="form-error" role="alert">{goalError}</p>}
        </RoundedDrawerBody>
        <div className="target-modal-actions">
          <Button variant="ghost" onClick={() => setIsCustomizing(false)}>Cancel</Button>
          <Button onClick={() => void saveGoals()} disabled={savingGoals}>{savingGoals ? 'Saving…' : 'Save'}</Button>
        </div>
      </RoundedDrawerContent>
    </RoundedDrawer>
  </section>
}

/** The week's body map. Untitled for this week; "Week of Nov 2" for others, like iOS. */
export function MuscleMapCardView({ items, weekStart, targets }: { items: MuscleItem[] | undefined; weekStart: number; targets?: TargetItem[] }) {
  const [lastLoaded, setLastLoaded] = useState<{ items: MuscleItem[]; weekStart: number }>()
  if (items !== undefined && (lastLoaded?.items !== items || lastLoaded.weekStart !== weekStart)) {
    setLastLoaded({ items, weekStart })
  }
  const shownWeek = lastLoaded?.weekStart ?? weekStart
  const isThisWeek = shownWeek === getThisWeekStart()
  return <section className="hm-card is-large hm-map" aria-label={isThisWeek ? 'Muscles trained this week' : 'Muscles trained that week'}>
    {!isThisWeek && <p className="hm-map-title">Week of {new Date(shownWeek).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}</p>}
    <BodyMap items={lastLoaded?.items} revealWeek={lastLoaded?.weekStart} period={isThisWeek ? 'this week' : 'that week'} weeklyTargets={isThisWeek && targets && targets.length > 0 ? targets : undefined} />
  </section>
}

function getThisWeekStart() {
  const start = new Date()
  start.setHours(0, 0, 0, 0)
  start.setDate(start.getDate() - start.getDay())
  return start.getTime()
}

export class CommunityActivityErrorBoundary extends Component<{ children: ReactNode }, { hasError: boolean }> {
  state = { hasError: false }

  static getDerivedStateFromError() {
    return { hasError: true }
  }

  render() {
    if (this.state.hasError) {
      return <section className="hm-section"><HomeSectionHeader title="Community Activity" /><p className="hm-message">Community activity is temporarily unavailable.</p></section>
    }
    return this.props.children
  }
}

function shortAgo(timestamp: number) {
  const minutes = Math.max(0, Math.round((Date.now() - timestamp) / 60000))
  if (minutes < 1) return 'now'
  if (minutes < 60) return `${minutes} min ago`
  const hours = Math.round(minutes / 60)
  if (hours < 24) return `${hours} hr ago`
  const days = Math.round(hours / 24)
  if (days < 7) return `${days} day${days === 1 ? '' : 's'} ago`
  return `${Math.round(days / 7)} wk ago`
}

function CommunityAvatar({ item, rank }: { item: FeedItem; rank?: number }) {
  const [failed, setFailed] = useState(false)
  return <span className="hm-avatar-box">
    <span className="hm-avatar">{item.userImageUrl && !failed ? <img src={item.userImageUrl} alt="" onError={() => setFailed(true)} /> : getInitials(item.userName, item.userEmail)}</span>
    {rank != null && <span className="hm-rank">#{rank}</span>}
  </span>
}

/** iOS `HomeCommunitySectionView`: a sideways row of recent workouts, top-five ranks badged. */
export function CommunityActivitySection({ isGuest = false }: { isGuest?: boolean }) {
  const feed = useQuery(api.home.activityFeed, { limit: 20 }) as FeedItem[] | undefined
  const board = useQuery(api.home.leaderboard, isGuest ? 'skip' : {}) as Array<{ userId: string; rank?: number | null }> | undefined
  const ranks = useMemo(() => new Map((board ?? []).flatMap((entry) => entry.rank != null && entry.rank >= 1 && entry.rank <= 5 ? [[String(entry.userId), entry.rank] as const] : [])), [board])
  return <section className="hm-section" aria-labelledby="hm-community-title">
    <HomeSectionHeader id="hm-community-title" title="Community Activity"><a className="hm-glass-btn" href={appHref('/feed')}>View feed</a></HomeSectionHeader>
    {feed === undefined ? null : feed.length === 0
      ? <p className="hm-message">Recent workouts from the community will appear here.</p>
      : <div className="hm-row-scroll">{feed.map((item, index) => {
        const rank = ranks.get(String(item.userId))
        const streak = Math.max(item.streak ?? 1, 1)
        return <a key={String(item.id)} className="hm-tile hm-press hm-reveal" style={revealStyle(index)} href={appHref(`/users/${encodeURIComponent(item.userId)}`)} aria-label={[item.userName, rank && `rank ${rank}`, shortAgo(item.startedAt), `${item.exercisesCount} exercises`, `${streak} day streak`].filter(Boolean).join(', ')}>
          <div className="hm-tile-top"><CommunityAvatar item={item} rank={rank} /><span className="hm-tile-ago">{shortAgo(item.startedAt)}</span></div>
          <span className="hm-tile-name">{item.userName}</span>
          <span className="hm-tile-detail">{item.exercisesCount} ex&nbsp; · &nbsp;<Flame size={11} fill="currentColor" strokeWidth={0} />{streak}d</span>
        </a>
      })}</div>}
  </section>
}

function getMainExercise(session: SessionItem) {
  return (session.exercises ?? []).reduce<SessionExercise | null>(
    (best, item) => (best == null || (item.setCount ?? 0) > (best.setCount ?? 0) ? item : best),
    null,
  )
}

function sessionTitle(session: SessionItem) {
  return session.title || session.topCategoryNames?.join(', ') || session.exercises?.slice(0, 2).map((item) => item.exerciseName).join(', ') || 'Workout'
}

/** iOS Home's "Previous sessions": the last five workouts, one card each. */
export function PreviousSessionsSection({ sessions }: { sessions: SessionItem[] | undefined }) {
  const convex = useConvex()
  return <section className="hm-section" aria-labelledby="hm-sessions-title">
    <HomeSectionHeader id="hm-sessions-title" title="Previous sessions"><a className="hm-glass-btn" href={appHref('/sessions')}>View all</a></HomeSectionHeader>
    {sessions === undefined ? <p className="hm-message">Loading sessions…</p> : sessions.length === 0
      ? <p className="hm-message">Completed workouts will show up here after your first synced session.</p>
      : <ul className="hm-list">{sessions.slice(0, 5).map((session, index) => {
        const main = getMainExercise(session)
        return <li key={String(session.id)} className="hm-reveal" style={revealStyle(index)}>
          <a className="hm-row hm-press" href={appHref(`/sessions/${encodeURIComponent(session.id)}`)} onPointerEnter={() => convex.prewarmQuery({ query: api.sessions.getByIdWithSets, args: { sessionId: session.id } })}>
            <ExerciseIconBadge className="is-small" color={sessionSetTint(session.totalSets)} exercise={main ? { name: main.exerciseName, icon: main.icon, exerciseType: main.exerciseType } : null} />
            <span className="hm-row-text">
              <span className="hm-row-title">{sessionTitle(session)}</span>
              <span className="hm-row-detail">{formatRelativeDate(session.startedAt)} · {session.exercises?.length ?? 0} exercise{session.exercises?.length === 1 ? '' : 's'}</span>
            </span>
            <span className="hm-row-meta">{session.totalSets} {session.totalSets === 1 ? 'set' : 'sets'}</span>
            <ChevronRight className="hm-chevron" size={16} strokeWidth={2.6} />
          </a>
        </li>
      })}</ul>}
  </section>
}

/** iOS `HomeRecentExercisesView`: the exercises you used last, as a sideways row. */
export function RecentExercisesSection({ exercises, isGuest = false }: { exercises: ExerciseItem[] | undefined; isGuest?: boolean }) {
  const convex = useConvex()
  if (!exercises?.length) return null
  const prefetch = (exerciseId: string) => {
    convex.prewarmQuery({ query: api.sessions.getExerciseOverview, args: { exerciseId } })
    convex.prewarmQuery({ query: api.sessions.getExerciseProgress, args: { exerciseId, historyLimit: 20 } })
  }
  return <section className="hm-section" aria-labelledby="hm-exercises-title">
    <HomeSectionHeader id="hm-exercises-title" title="Recent Exercises">
      <a className="hm-glass-btn" href={appHref('/exercises')}>View all</a>
      {!isGuest && <a className="hm-glass-btn is-icon" href={appHref('/exercises/new')} aria-label="Create exercise"><Plus size={15} strokeWidth={2.6} /></a>}
    </HomeSectionHeader>
    <div className="hm-row-scroll">{exercises.slice(0, 12).map((exercise, index) => <a key={String(exercise.id)} className="hm-tile hm-press hm-reveal" style={revealStyle(index)} href={appHref(`/exercises/${encodeURIComponent(exercise.id)}`)} onPointerEnter={() => prefetch(String(exercise.id))}>
      <div className="hm-tile-top"><ExerciseIconTile plain exercise={exercise} className="hm-tile-icon" /><span className="hm-tile-ago">{formatRelativeDate(exercise.lastUsedAt)}</span></div>
      <span className="hm-tile-name is-two-line">{exercise.name}</span>
    </a>)}</div>
  </section>
}

export function FeedbackSection() {
  const sendFeedback = useMutation(api.home.sendFeedback)
  const [message, setMessage] = useState('')
  const [sent, setSent] = useState(false)
  const [sending, setSending] = useState(false)
  async function submit() {
    if (message.trim().length < 3) return
    setSending(true)
    try { await sendFeedback({ message: message.trim() }); setMessage(''); setSent(true) } finally { setSending(false) }
  }
  return <section className="hm-section" aria-labelledby="hm-feedback-title">
    <HomeSectionHeader id="hm-feedback-title" title="Send feedback" />
    <div className="hm-card hm-feedback">
      <textarea value={message} onChange={(event) => { setMessage(event.target.value); setSent(false) }} placeholder="Bugs, ideas, rough edges…" aria-label="Feedback" maxLength={2000} />
      <div className="hm-feedback-foot">
        <span>{message.length}/2000</span>
        <button type="button" className="hm-glass-btn" onClick={() => void submit()} disabled={sending || message.trim().length < 3}>{sent ? <><Check size={13} strokeWidth={3} />Sent</> : <><Send size={13} strokeWidth={2.4} />{sending ? 'Sending…' : 'Send'}</>}</button>
      </div>
    </div>
  </section>
}
