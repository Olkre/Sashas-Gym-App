import { useMemo, useState, type CSSProperties, type ReactNode } from 'react'
import { GlassLayer, type GlassOptics } from '@/components/liquid-glass'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { AppIcon } from '../../components/icons/AppIcon'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { appHref } from '../../app-paths'
import { useAppearance } from '../../app/appearance'
import { navigate } from '../../navigation'
import { isEmbeddedDemo, isScriptedDemo } from '../demo/demo'
import { HomeBodyWeightView } from './HomeBodyWeightView'
import { HomeHighlightsStrip } from './HomeHighlightsStripView'
import { HomePlannedWorkoutsView } from './HomePlannedWorkoutsView'
import {
  CommunityActivityErrorBoundary,
  CommunityActivitySection,
  FeedbackSection,
  MuscleMapCardView,
  PreviousSessionsSection,
  ProfileAvatar,
  RecentExercisesSection,
  WeeklyTargetSection,
  getProfileImageUrl,
} from './HomeSections'
import { HomeWeekCalendar, getWeekStart } from './HomeWeekCalendarView'
import { beginStartFlourish } from './start-session-flourish'
import './home.css'

/**
 * Start session is near-black Liquid Glass (white in dark mode) that lets the cards behind it
 * show through faintly, as on iOS. The kit's default rim and bevel read as a thick 3D edge at this size, so they are
 * toned down to the thin edge iOS draws.
 */
const ACTION_OPTICS: GlassOptics = { bevel: 0.2, rim: 0.3, inner: 0.2, light: 0.6, fresnel: 0.2, reflection: 0, caustic: 0, mirror: 0, dispersion: 0, cursorLight: false, shadow: 0.3 }
const actionGlass = {
  light: <GlassLayer key="light" tint={0.93} blur={1.5} optics={{ ...ACTION_OPTICS, tintColor: '#0b0b0b' }} />,
  dark: <GlassLayer key="dark" tint={0.95} blur={1.5} optics={{ ...ACTION_OPTICS, tintColor: '#ffffff', dark: { tint: 0.95 } }} />,
}

const api = anyApi

function getTimeZone() {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'America/New_York'
  } catch {
    return 'America/New_York'
  }
}

/** The streak before and after starting: the day's first workout adds a day to it. */
function streakAfterStart(calendar: { streak?: number; sessions?: { date: string; count: number }[] } | null | undefined) {
  if (!calendar || calendar.streak === undefined) return null
  const now = new Date()
  const today = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
  const trainedToday = calendar.sessions?.some(item => item.date === today && item.count > 0) ?? false
  return { from: calendar.streak, to: trainedToday ? calendar.streak : calendar.streak + 1 }
}

/** BlurReveal.stagger: sections come into focus one after another, top down. */
function Reveal({ index, order, id, children }: { index: number; order: number; id?: string; children: ReactNode }) {
  return <div id={id} className="hm-reveal" style={{ '--i': index, '--o': order, order } as CSSProperties}>{children}</div>
}

/** The web take on Fast Gym's Home (ios/FastGym/features/home/HomeViewController.swift).
 * Phones get iOS's single column; wider screens split it into two. */
export function HomeScreen({ isGuest = false }: { isGuest?: boolean; onExitGuest?: () => void } = {}) {
  const [isDark] = useAppearance()
  const [selectedWeekStart, setSelectedWeekStart] = useState(() => getWeekStart())
  const timeZone = useMemo(() => getTimeZone(), [])
  const currentUser = useQuery(api.users.me, isGuest ? 'skip' : {})
  const signInHref = `${window.location.pathname}?signin=1`
  const calendar = useQuery(api.home.calendarSummary, { days: 180, timeZone })
  const targets = useQuery(api.home.recommendedToTrain, { timeZone })
  const muscles = useQuery(api.home.muscleUsageSummary, { timeZone, weekAnchor: selectedWeekStart })
  const sessions = useQuery(api.home.recentSessions, { limit: 5 })
  const exercises = useQuery(api.home.recentExercises, { limit: 12 })
  const progress = useQuery(api.home.weightProgress, { limit: 45 })
  const unfinished = useQuery(api.home.unfinishedSession, isGuest ? 'skip' : {}) as
    { hasUnfinished: boolean; session?: { id: string; startedAt: number } } | undefined
  const activeSession = unfinished?.session
  const activeWorkout = useQuery(api.sessions.getMineByIdWithSets, activeSession ? { sessionId: activeSession.id } : 'skip') as
    { exercises: unknown[] } | null | undefined
  // Opened with data already on hand (cached or live): show it at once
  // rather than fading it in, as if it had never been away.
  const [instant] = useState(() => calendar !== undefined)
  const createSession = useMutation(api.home.createSession)
  const [starting, setStarting] = useState(false)
  const [startMessage, setStartMessage] = useState('')

  async function handleStartSession() {
    if (activeSession) {
      // The embedded demo already has today's workout. Replay its start without creating another.
      if (isEmbeddedDemo) {
        const count = calendar?.streak ?? 0
        const flourish = beginStartFlourish({ from: Math.max(0, count - 1), to: count }, true)
        if (flourish) {
          flourish.open(() => navigate('/session', { animate: false }))
          return
        }
      }
      void navigate('/session')
      return
    }
    setStarting(true); setStartMessage('')
    // iOS's Start session fire: it rises from the bar and the workout opens under it.
    const flourish = beginStartFlourish(streakAfterStart(calendar))
    try {
      await createSession({ startedAt: Date.now() })
      trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'home' })
      if (flourish) flourish.open(() => navigate('/session', { animate: false }))
      else void navigate('/session')
    } catch (error) {
      flourish?.cancel()
      setStartMessage(error instanceof Error ? error.message : 'Could not start session.')
    } finally { setStarting(false) }
  }

  const profileImageUrl = getProfileImageUrl(currentUser as Record<string, unknown> | null | undefined)
  const firstName = currentUser?.name?.split(/\s+/)[0]
  const startLabel = starting ? 'Starting…' : unfinished?.hasUnfinished ? 'Continue session' : 'Start session'
  const exerciseCount = activeWorkout?.exercises.length
  const startDetail = activeSession
    ? `Started ${new Date(activeSession.startedAt).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}${exerciseCount === undefined ? '' : ` · ${exerciseCount} ${exerciseCount === 1 ? 'exercise' : 'exercises'}`}`
    : null

  return <div className={instant ? 'dash hm is-instant' : 'dash hm'} data-theme={isDark ? 'dark' : 'light'}>
    <main className="dash-main hm-main" id="home">
      <a className="skip-link" href={appHref('/dashboard#home-content')}>Skip to content</a>
      <header className="hm-header">
        <div className="hm-header-text">
          <p className="hm-eyebrow">{new Date().toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' })}</p>
          <h1 className="hm-title">{isGuest ? 'Preview dashboard' : `Welcome back, ${firstName || 'athlete'}`}</h1>
          {isGuest && <p className="hm-guest-note">Sample training data</p>}
        </div>
        <div className="hm-header-actions">
          <button type="button" data-ai-only className="hm-glass-btn is-large" aria-label="Ask coach" onClick={() => navigate('/chat')}><AppIcon name="sparkles" size={15} /><span className="max-sm:hidden">Ask coach</span></button>
          {!isGuest && <ProfileAvatar name={currentUser?.name} email={currentUser?.email} imageUrl={profileImageUrl} showUsage />}
        </div>
      </header>
      {startMessage && <p className="hm-error" role="alert">{startMessage}</p>}
      <div id="home-content" className="hm-grid">
        {/* Two columns on wide screens; phones flatten them into iOS's order. */}
        <div className="hm-col">
          <Reveal index={0} order={0}><HomeHighlightsStrip calendar={calendar} monthAnchor={selectedWeekStart} /></Reveal>
          <Reveal index={1} order={1}><HomeWeekCalendar summary={calendar} selectedWeekStart={selectedWeekStart} onWeekChange={setSelectedWeekStart} canOpenWorkouts={!isGuest} /></Reveal>
          <Reveal index={2} order={2}><MuscleMapCardView items={muscles} weekStart={selectedWeekStart} targets={targets} /></Reveal>
          <Reveal index={3} order={4} id="progress"><HomeBodyWeightView progress={progress} isGuest={isGuest} /></Reveal>
          <Reveal index={4} order={7} id="sessions"><PreviousSessionsSection sessions={sessions} /></Reveal>
        </div>
        <div className="hm-col">
          <Reveal index={1} order={3} id="goals"><WeeklyTargetSection items={targets} isGuest={isGuest} /></Reveal>
          <Reveal index={2} order={5} id="community"><CommunityActivityErrorBoundary><CommunityActivitySection isGuest={isGuest} /></CommunityActivityErrorBoundary></Reveal>
          <Reveal index={3} order={6} id="exercises"><RecentExercisesSection exercises={exercises} isGuest={isGuest} /></Reveal>
          <Reveal index={4} order={8} id="plans"><HomePlannedWorkoutsView isGuest={isGuest} /></Reveal>
          {!isGuest && <Reveal index={5} order={9}><FeedbackSection /></Reveal>}
        </div>
      </div>
      <div className="hm-action-dock">
        {isScriptedDemo
          ? <button type="button" className="hm-action" data-glass-host="" onClick={() => void handleStartSession()} disabled={starting || unfinished === undefined}>{!isEmbeddedDemo && actionGlass[isDark ? 'dark' : 'light']}<span className="hm-action-title"><AppIcon name="bolt" size={23} />{starting ? 'Starting…' : 'Start session'}</span></button>
          : isGuest
          ? <a className="hm-action" data-glass-host="" href={appHref(signInHref)}>{actionGlass[isDark ? 'dark' : 'light']}<span className="hm-action-title"><AppIcon name="bolt" size={23} />Sign in to train</span></a>
          : <button type="button" className="hm-action" data-glass-host="" onClick={() => void handleStartSession()} disabled={starting || unfinished === undefined}>
            {actionGlass[isDark ? 'dark' : 'light']}
            <span className="hm-action-title"><AppIcon name="bolt" size={23} />{startLabel}</span>
            {startDetail && <span className="hm-action-detail">{startDetail}</span>}
          </button>}
      </div>
    </main>
  </div>
}
