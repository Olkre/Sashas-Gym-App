import { appHref } from '../../app-paths'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Trophy } from 'lucide-react'
import { Button } from '../../components/ui/button'
import { CommunityColorIcon, FlameColorIcon } from '../../app/sidebar-icons'
import { TabChips, TabEmpty, TabLoading, TabPage, TabPill, TabSection } from '../../app/TabPage'
import { useMemo, useState } from 'react'

const api = anyApi

type LeaderboardEntry = {
  userId: string
  userName: string
  userEmail: string | null
  userImageUrl: string | null
  sessionsCount: number
  setsCount: number
  streak: number
  rank: number | null
  isSelf: boolean
  isFollowing: boolean
  isFollowedBy: boolean
  isFriend: boolean
}
type Filter = 'all' | 'following'

function getInitials(name: string | null | undefined, email: string | null | undefined) {
  const value = name?.trim() || email?.split('@')[0] || 'Member'
  return value
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part[0])
    .join('')
    .toUpperCase()
}

function getFollowLabel(entry: LeaderboardEntry, updatingUserId: string | null) {
  if (updatingUserId === entry.userId) return entry.isFollowing ? 'Unfollowing…' : 'Following…'
  if (entry.isFriend) return 'Friends'
  if (entry.isFollowing) return 'Following'
  if (entry.isFollowedBy) return 'Follow back'
  return 'Follow'
}

const avatarColors = ['#2a78d6', '#7b5cf0', '#14a38b', '#e8792b', '#d6457f', '#3c9d4e']
function avatarColor(id: string) {
  let hash = 0
  for (const char of id) hash = (hash * 31 + char.charCodeAt(0)) | 0
  return avatarColors[Math.abs(hash) % avatarColors.length]
}

function LeaderboardAvatar({ entry }: { entry: LeaderboardEntry }) {
  const [imageFailed, setImageFailed] = useState(false)
  return <span className="tab-avatar" style={{ background: avatarColor(entry.userId) }}>
    {entry.userImageUrl && !imageFailed ? <img src={entry.userImageUrl} alt="" onError={() => setImageFailed(true)} /> : getInitials(entry.userName, entry.userEmail)}
  </span>
}

function LeaderboardRow({ entry, updatingUserId, onToggleFollow }: { entry: LeaderboardEntry; updatingUserId: string | null; onToggleFollow: (entry: LeaderboardEntry) => void }) {
  const medal = entry.rank !== null && entry.rank <= 3
  const profile = appHref(`/users/${encodeURIComponent(entry.userId)}`)
  return <li className="tab-row-item">
    <div className="tab-person">
      <span className={`tab-rank ${medal ? `is-medal rank-${entry.rank}` : ''}`} aria-label={entry.rank !== null ? `Rank ${entry.rank}` : 'Unranked'}>{entry.rank ?? '–'}</span>
      <a href={profile} aria-label={`View ${entry.userName}’s profile`}>
        <LeaderboardAvatar entry={entry} />
        <span className="grid min-w-0 gap-0.5">
          <strong className="truncate text-[0.9375rem] font-semibold tracking-tight">{entry.userName}</strong>
          <span className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-muted-foreground">
            <span className="tabular-nums">{entry.setsCount} sets · {entry.sessionsCount} sessions</span>
            {entry.streak > 0 && <span className="inline-flex items-center gap-1" aria-label={`${entry.streak} day workout streak`}><FlameColorIcon className="size-3.5" />{entry.streak} days</span>}
            {entry.isFollowedBy && !entry.isSelf && <span className="font-medium text-[var(--sgym-accent)]">Follows you</span>}
          </span>
        </span>
      </a>
      {entry.isSelf
        ? <TabPill className="bg-[color-mix(in_srgb,var(--sgym-accent)_12%,transparent)] text-[var(--sgym-accent)]">You</TabPill>
        : <Button size="sm" variant={entry.isFollowing || entry.isFriend ? 'outline' : 'default'} className="min-w-24 rounded-full" disabled={updatingUserId !== null} onClick={() => onToggleFollow(entry)}>{getFollowLabel(entry, updatingUserId)}</Button>}
    </div>
  </li>
}

export function LeaderboardPage({ isGuest = false }: { isGuest?: boolean }) {
  const [filter, setFilter] = useState<Filter>('all')
  const [updatingUserId, setUpdatingUserId] = useState<string | null>(null)
  const [followError, setFollowError] = useState('')
  const list = useQuery(api.home.leaderboard, isGuest ? 'skip' : {}) as LeaderboardEntry[] | undefined
  const followUser = useMutation(api.users.followUser)
  const unfollowUser = useMutation(api.users.unfollowUser)

  const entries = useMemo(() => {
    if (!list) return []
    if (filter === 'following') return list.filter((entry) => entry.isFollowing || entry.isFriend)
    return list
  }, [filter, list])

  async function toggleFollow(entry: LeaderboardEntry) {
    if (updatingUserId || entry.isSelf) return
    setUpdatingUserId(entry.userId)
    setFollowError('')
    try {
      if (entry.isFollowing) await unfollowUser({ userId: entry.userId })
      else await followUser({ userId: entry.userId })
    } catch (error) {
      setFollowError(error instanceof Error ? error.message : 'Could not update this follow.')
    } finally {
      setUpdatingUserId(null)
    }
  }

  const me = list?.find((entry) => entry.isSelf)
  const myProfile = <a className="app-glass-capsule" href={appHref('/profile')} aria-label={me?.rank != null ? `You’re number ${me.rank}. Open your profile` : 'Your profile'}><Trophy size={17} className="text-amber-500" />{me?.rank != null ? `#${me.rank}` : 'You'}</a>

  return <TabPage title="Community" back="/dashboard" description="Most active athletes in the last 2 months" actions={isGuest ? undefined : myProfile}>
    {!isGuest && <TabChips label="Leaderboard filter" options={['all', 'following'] as const} value={filter} onChange={setFilter} format={(value) => value === 'all' ? 'Everyone' : 'Following'} />}
    {isGuest ? <TabEmpty icon={<CommunityColorIcon />} title="Sign in to see the leaderboard"><p>Follow athletes and compare recent training activity.</p><Button size="lg" className="rounded-full" render={<a href={appHref('/leaderboard?signin=1')} />} nativeButton={false}>Sign in</Button></TabEmpty>
      : list === undefined ? <TabLoading rows={6} />
        : entries.length === 0 ? <TabEmpty icon={<CommunityColorIcon />} title={filter === 'following' ? 'No followed athletes yet' : 'No recent activity'}><p>{filter === 'following' ? 'Follow athletes from Everyone to see them here.' : 'Completed workouts from the community will appear here.'}</p></TabEmpty>
          : <TabSection title="Leaderboard" detail="Sessions + sets"><>{entries.map((entry) => <LeaderboardRow key={entry.userId} entry={entry} updatingUserId={updatingUserId} onToggleFollow={(value) => void toggleFollow(value)} />)}</></TabSection>}
    {followError && <p className="text-sm text-destructive" role="alert">{followError}</p>}
    {!isGuest && <p className="text-center text-xs text-muted-foreground">Rankings count completed sessions and meaningful sets.</p>}
  </TabPage>
}
