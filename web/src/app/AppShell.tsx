import { useState, type ReactNode } from 'react'
import { ChatApp, SidebarNavLink } from '@sgym/chat'
import { CompactTabMenu } from './CompactTabMenu'
import { CoachExerciseComposer } from '../features/coach/CoachExerciseComposer'
import { SharedCoachChat } from '../features/coach/SharedCoachChat'
import { useCoachMentions } from '../features/coach/useCoachMentions'
import { sharedCoachEnabled } from '../features/coach/shared-coach-mode'
import { clearCoachPrompt, useCoachPrompt } from '../features/coach/ask-coach'
import { useDeviceSetting } from './device-settings'
import { isDemo } from '../features/demo/demo'
import { DemoCoachChat } from '../features/demo/DemoCoachChat'
import { appHref, isChatPath, isEmbeddedChatPath } from '../app-paths'
import { CommunityColorIcon, CommunitySolidIcon, DashboardColorIcon, DashboardSolidIcon, ExercisesColorIcon, ExercisesSolidIcon, PlansColorIcon, PlansSolidIcon, SessionsColorIcon, SessionsSolidIcon, SettingsColorIcon, SettingsSolidIcon } from './sidebar-icons'

const links = [
  { href: '/app', label: 'Dashboard', icon: DashboardSolidIcon, color: DashboardColorIcon, match: (path: string) => path === '/' || path === '/dashboard' },
  { href: '/sessions', label: 'Sessions', icon: SessionsSolidIcon, color: SessionsColorIcon, match: (path: string) => path === '/sessions' || path.startsWith('/sessions/') || path === '/session' },
  { href: '/planned-workouts', label: 'Workout plans', icon: PlansSolidIcon, color: PlansColorIcon, match: (path: string) => path.startsWith('/planned-workouts') },
  { href: '/exercises', label: 'Exercises', icon: ExercisesSolidIcon, color: ExercisesColorIcon, match: (path: string) => path.startsWith('/exercises') },
  { href: '/feed', label: 'Community', icon: CommunitySolidIcon, color: CommunityColorIcon, match: (path: string) => path === '/feed' || path === '/leaderboard' || path.startsWith('/users/') },
]

/**
 * The chat's sidebar is the app's sidebar: page links sit under "New chat",
 * chat history below them. The chat stays mounted on every page so a reply
 * keeps streaming while you look at something else.
 */
export function AppShell({ path, chatVisible, children }: { path: string; chatVisible: boolean; children: ReactNode }) {
  const chat = chatVisible
  const embedded = isEmbeddedChatPath(path)
  const profile = path === '/settings' || path.startsWith('/settings/') || path === '/profile' || path === '/badges' || path === '/year-in-training'
  const coach = isChatPath(path)
  const [lastCoachPath, setLastCoachPath] = useState('/chat')
  if (chatVisible && !embedded && lastCoachPath !== path) setLastCoachPath(path)

  const showTabs = !embedded && path !== '/session' && !/^\/exercises(?:\/(?:new|create)?)?$/.test(path) && !path.endsWith('/edit')
  const nav = links.map(({ href, label, icon: Icon, color: ColorIcon, match }) => (
    <SidebarNavLink key={href} href={appHref(href)} label={label} icon={<Icon />} activeIcon={<ColorIcon />} active={!chat && match(path)} />
  ))
  const prompt = useCoachPrompt()
  const ai = useDeviceSetting('ai')
  const mentions = useCoachMentions(!embedded)
  const CoachChat = isDemo ? DemoCoachChat : sharedCoachEnabled ? SharedCoachChat : ChatApp
  return <>
    <CoachChat
      presentation={embedded ? 'embedded' : 'app'}
      composerInput={embedded ? undefined : CoachExerciseComposer}
      mentions={mentions}
      prompt={prompt}
      onPromptSent={clearCoachPrompt}
      brand="SGym"
      nav={nav}
      footerNav={<SidebarNavLink href={appHref('/settings')} label="Profile" icon={<SettingsSolidIcon />} activeIcon={<SettingsColorIcon />} active={profile} />}
      pathname={`/app${path === '/' ? '' : path}`}
      chatVisible={chat}
      page={<div className="app-page">{children}</div>}
    />
    {showTabs && <CompactTabMenu selected={coach ? 'coach' : profile ? 'profile' : 'home'} coachHref={ai ? lastCoachPath : undefined} />}
  </>
}
