import { Fragment, Suspense, useEffect, useLayoutEffect, useState } from 'react'
import { preloadWhenIdle, preloadableLazy } from './lib/preloadable-lazy'
import { HomeScreen } from './features/home/HomeScreen'
import { DetailPageBoundary } from './app/DetailPage'
import { navigate, scrollForRoute, usePathname } from './navigation'
import { ExerciseIconJobs } from './features/exercises/ExerciseIconJobs'
import { AppShell } from './app/AppShell'
import { TabLoading } from './app/TabPage'
import { ChatUnavailable, useChatAccess } from './app/chat-access'
import { isChatPath, isEmbeddedChatPath } from './app-paths'
import { useDeviceSetting } from './app/device-settings'
import { SessionDeletionSnackbar } from './features/history/SessionDeletionSnackbar'

const CommunityFeedScreen = preloadableLazy(() => import('./features/home/CommunityFeedScreen'), module => module.CommunityFeedScreen)
const LeaderboardPage = preloadableLazy(() => import('./features/home/LeaderboardScreen'), module => module.LeaderboardPage)
const CommunityProfileScreen = preloadableLazy(() => import('./features/home/CommunityProfileScreen'), module => module.CommunityProfileScreen)
const AgentLab = preloadableLazy(() => import('./AgentLab'), module => module.AgentLab)
const CoachReview = preloadableLazy(() => import('./CoachReview'), module => module.CoachReview)
const ExerciseLibraryScreen = preloadableLazy(() => import('./features/exercises/ExerciseLibraryScreen'), module => module.ExerciseLibraryScreen)
const ExerciseDetailScreen = preloadableLazy(() => import('./features/exercises/ExerciseDetailScreen'), module => module.ExerciseDetailScreen)
const PastWorkoutScreen = preloadableLazy(() => import('./features/history/PastWorkoutScreen'), module => module.PastWorkoutScreen)
const PlannedWorkoutDetailScreen = preloadableLazy(() => import('./features/history/PlannedWorkoutDetailScreen'), module => module.PlannedWorkoutDetailScreen)
const AccountSettingsPage = preloadableLazy(() => import('./features/settings/SettingsScreen'), module => module.AccountSettingsPage)
const ExerciseEditorPage = preloadableLazy(() => import('./features/exercises/ExerciseEditScreen'), module => module.ExerciseEditorPage)
const WorkoutPlansPage = preloadableLazy(() => import('./features/history/WorkoutLibraryScreen'), module => module.WorkoutPlansPage)
const SessionsPage = preloadableLazy(() => import('./features/history/HistoryScreen'), module => module.SessionsPage)
const AppVersionsPage = preloadableLazy(() => import('./features/settings/AppVersionsScreen'), module => module.AppVersionsPage)
const BadgesPage = preloadableLazy(() => import('./features/settings/BadgesScreen'), module => module.BadgesPage)
const YearInTrainingPage = preloadableLazy(() => import('./features/settings/YearInTrainingScreen'), module => module.YearInTrainingPage)
const CurrentSessionPage = preloadableLazy(() => import('./features/workout/SessionScreen'), module => module.CurrentSessionPage)
const EditSessionPage = preloadableLazy(() => import('./features/workout/SessionScreen'), module => module.EditSessionPage)

/** Most-visited first: once the app is up, every screen's code is fetched in the background. */
const screens = [SessionsPage, CurrentSessionPage, ExerciseLibraryScreen, ExerciseDetailScreen, PastWorkoutScreen, AccountSettingsPage,
  CommunityFeedScreen, CommunityProfileScreen, LeaderboardPage, WorkoutPlansPage, PlannedWorkoutDetailScreen, ExerciseEditorPage,
  BadgesPage, YearInTrainingPage, AppVersionsPage]

function getDetailRoute(path: string, isGuest: boolean) {
  if (path === '/year-in-training') return <DetailPageBoundary><YearInTrainingPage isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/admin/app-versions') return <DetailPageBoundary><AppVersionsPage isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/badges') return <DetailPageBoundary><BadgesPage isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/planned-workouts') return <DetailPageBoundary><WorkoutPlansPage isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/sessions') return <DetailPageBoundary><SessionsPage isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/labs/agents') return <DetailPageBoundary><AgentLab isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/labs/coach-review') return <DetailPageBoundary><CoachReview isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/feed') return <DetailPageBoundary><CommunityFeedScreen isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/leaderboard') return <LeaderboardPage isGuest={isGuest} />
  if (path === '/profile') return <DetailPageBoundary><CommunityProfileScreen isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/exercises/new') return <DetailPageBoundary><ExerciseEditorPage isGuest={isGuest} /></DetailPageBoundary>
  const exerciseEdit = path.match(/^\/exercises\/([^/]+)\/edit$/)
  if (exerciseEdit) return <DetailPageBoundary><ExerciseEditorPage exerciseId={exerciseEdit[1]} isGuest={isGuest} /></DetailPageBoundary>
  if (path === '/session') return <DetailPageBoundary><CurrentSessionPage isGuest={isGuest} /></DetailPageBoundary>
  const editMatch = path.match(/^\/sessions\/([^/]+)\/edit$/)
  if (editMatch) {
    let id = editMatch[1]
    try { id = decodeURIComponent(id) } catch { /* The error boundary handles unavailable IDs. */ }
    return <DetailPageBoundary><EditSessionPage sessionId={id} isGuest={isGuest} /></DetailPageBoundary>
  }
  const planMatch = path.match(/^\/planned-workouts\/([^/]+)$/)
  if (planMatch) {
    let id = planMatch[1]
    try { id = decodeURIComponent(id) } catch { /* The error boundary handles unavailable IDs. */ }
    return <DetailPageBoundary><PlannedWorkoutDetailScreen plannedWorkoutId={id} isGuest={isGuest} /></DetailPageBoundary>
  }
  const match = path.match(/^\/(users|exercises|sessions)\/([^/]+)$/)
  if (!match) return null
  let id = match[2]
  try { id = decodeURIComponent(id) } catch { /* The error boundary handles unavailable IDs. */ }
  const page = match[1] === 'users' ? <CommunityProfileScreen userId={id} isGuest={isGuest} />
    : match[1] === 'sessions' ? <PastWorkoutScreen sessionId={id} isGuest={isGuest} />
      : <ExerciseDetailScreen exerciseId={id} isGuest={isGuest} />
  return <DetailPageBoundary>{page}</DetailPageBoundary>
}

/** Tabs retain their view state, as Swift's NavigationStacks do. */
export function AppRoutes({ isGuest = false, onExitGuest }: { isGuest?: boolean; onExitGuest?: () => void }) {
  const path = usePathname()
  const chatAllowed = useChatAccess(isGuest)
  const ai = useDeviceSetting('ai')
  const chat = chatAllowed && isChatPath(path)
  const exercisesRoot = path === '/exercises'
  const inExercises = exercisesRoot || path.startsWith('/exercises/')
  const [visitedExercises, setVisitedExercises] = useState(exercisesRoot)
  if (exercisesRoot && !visitedExercises) setVisitedExercises(true)
  const detailRoute = chat ? null : isChatPath(path) ? <ChatUnavailable /> : getDetailRoute(path, isGuest)
  const activeHome = exercisesRoot || detailRoute || chat || path === '/coach' ? null : (path === '/settings' || path.startsWith('/settings/')) ? '/settings' : '/dashboard'
  const [visited, setVisited] = useState<string[]>(activeHome ? [activeHome] : [])
  if (activeHome && !visited.includes(activeHome)) setVisited([...visited, activeHome])

  useEffect(() => preloadWhenIdle(screens.map(screen => screen.preload)), [])

  useLayoutEffect(() => {
    if (!window.location.hash) window.scrollTo(0, scrollForRoute(window.location.pathname))
  }, [path])

  // The old coach page is replaced by the chat, and there is no chat while AI features are off.
  useLayoutEffect(() => {
    if (!ai && !isEmbeddedChatPath(path) && (path === '/coach' || isChatPath(path))) void navigate('/dashboard', { replace: true })
    else if (path === '/coach') void navigate('/chat', { replace: true })
  }, [ai, path])

  return <AppShell path={path} chatVisible={chat}>
    <ExerciseIconJobs isGuest={isGuest} />
    <SessionDeletionSnackbar />
    <Suspense fallback={<div className="dash"><main className="dash-main"><div className="dash-content"><TabLoading /></div></main></div>}>
    {visited.map(tab => <div key={tab} hidden={activeHome !== tab}>
      <DetailPageBoundary>{tab === '/dashboard'
        ? <HomeScreen isGuest={isGuest} onExitGuest={onExitGuest} />
        : <AccountSettingsPage isGuest={isGuest} />}</DetailPageBoundary>
    </div>)}
    {inExercises && visitedExercises && <div hidden={!exercisesRoot}><DetailPageBoundary><ExerciseLibraryScreen isGuest={isGuest} /></DetailPageBoundary></div>}
    {detailRoute && <Fragment key={path}>{detailRoute}</Fragment>}
    </Suspense>
  </AppShell>
}

export default AppRoutes
