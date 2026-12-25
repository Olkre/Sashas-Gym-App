import { useMemo } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'

export type BadgeCategory = 'milestones' | 'strength' | 'consistency' | 'volume' | 'exploration'

export type BadgeStatus = {
  id: string
  name: string
  description: string
  category: BadgeCategory
  icon: string
  lift?: string
  earned: boolean
  earnedAt: number | null
  progress: { current: number; target: number; met: boolean }
}

export type BadgesResponse = {
  badges: BadgeStatus[]
  earnedCount: number
  totalCount: number
  stats: { completedSessions: number; currentStreakDays: number }
}

export function useBadges(isGuest: boolean) {
  const timeZone = useMemo(() => Intl.DateTimeFormat().resolvedOptions().timeZone || 'America/New_York', [])
  const data = useQuery(anyApi.badges.listMine, isGuest ? 'skip' : { timeZone }) as BadgesResponse | undefined
  return { data, timeZone }
}
