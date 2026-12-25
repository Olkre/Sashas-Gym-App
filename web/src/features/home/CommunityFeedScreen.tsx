import { useState } from 'react'
import { useMutation, usePaginatedQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { BicepsFlexed } from 'lucide-react'
import { appHref } from '../../app-paths'
import { CommunityColorIcon } from '../../app/sidebar-icons'
import { TabEmpty, TabLoading, TabPage } from '../../app/TabPage'
import { AppIcon } from '../../components/icons/AppIcon'
import { Button } from '../../components/ui/button'
import { Card } from '../../components/ui/card'

const reactions = [
  { key: 'like', label: 'Like', icon: <AppIcon name="heart" size={15} /> },
  { key: 'strong', label: 'Strong', icon: <BicepsFlexed size={15} aria-hidden="true" /> },
  { key: 'fire', label: 'Fire', icon: <AppIcon name="flame" size={15} /> },
] as const

type Reaction = typeof reactions[number]['key']
type FeedPost = {
  id: string
  userId: string
  userName: string
  userImageUrl: string | null
  title: string | null
  startedAt: number
  durationMinutes: number | null
  setsCount: number
  exercisesCount: number
  exerciseNames: string[]
  records: { exerciseName: string; weightLb: number; reps: number; kind: 'weight' | 'reps' }[]
  recentRecords: boolean
  counts: Record<Reaction, number>
  myReaction: Reaction | null
  canReact: boolean
}

const dateFormat = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' })
const numbers = new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 })

function WorkoutPost({ post }: { post: FeedPost }) {
  const [avatarFailed, setAvatarFailed] = useState(false)
  const [pending, setPending] = useState(false)
  const [error, setError] = useState(false)
  const setReaction = useMutation(anyApi.communityFeed.setReaction)
  const date = new Date(post.startedAt)
  const unit = localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb'
  const weightMultiplier = unit === 'kg' ? 0.45359237 : 1
  const totals = [
    `${post.exercisesCount} ${post.exercisesCount === 1 ? 'exercise' : 'exercises'}`,
    `${post.setsCount} ${post.setsCount === 1 ? 'set' : 'sets'}`,
    post.durationMinutes != null ? `${post.durationMinutes} min` : null,
  ].filter(Boolean).join(' · ')

  async function react(reaction: Reaction) {
    setPending(true)
    setError(false)
    try {
      await setReaction({ sessionId: post.id, ...(post.myReaction !== reaction ? { reaction } : {}) })
    } catch {
      setError(true)
    } finally {
      setPending(false)
    }
  }

  return <Card role="article" className="app-reveal gap-4 px-4 py-4 sm:px-6 sm:py-5">
    <div className="flex items-center gap-3">
      <span className="tab-avatar bg-blue-700" aria-hidden="true">
        {post.userImageUrl && !avatarFailed
          ? <img src={post.userImageUrl} alt="" onError={() => setAvatarFailed(true)} />
          : post.userName.split(/\s+/).slice(0, 2).map((part) => part[0]).join('').toUpperCase()}
      </span>
      <div className="grid min-w-0 gap-0.5">
        <a className="break-words font-semibold hover:underline" href={appHref(`/users/${encodeURIComponent(post.userId)}`)}>{post.userName}</a>
        <time className="text-xs text-muted-foreground" dateTime={date.toISOString()}>{dateFormat.format(date)}</time>
      </div>
    </div>
    <div className="grid gap-1">
      <h2 className="break-words text-xl font-semibold tracking-tight">{post.title ?? 'Workout'}</h2>
      <p className="text-sm text-muted-foreground">{totals}</p>
      {post.exerciseNames.length > 0 && <p className="text-sm">{post.exerciseNames.join(' · ')}</p>}
    </div>
    {post.records.length > 0 && <div className="rounded-xl bg-muted/60 px-3 py-2.5">
      <h3 className="flex items-center gap-2 text-sm font-semibold">
        <AppIcon name="trophy" size={15} />{post.recentRecords ? 'Recent bests' : 'Personal records'}
      </h3>
      <ul className="mt-1.5 grid gap-1 text-sm text-muted-foreground">
        {post.records.map((record, index) => <li key={index}>
          {record.exerciseName} · {numbers.format(record.weightLb * weightMultiplier)} {unit} × {record.reps} · {record.kind === 'weight' ? 'Weight' : 'Reps'}
        </li>)}
      </ul>
    </div>}
    {(post.canReact || Object.values(post.counts).some((count) => count > 0)) && <div className="flex flex-wrap gap-2 border-t pt-3">
      {reactions.map(({ key, label, icon }) => post.canReact
        ? <Button key={key} size="sm" variant={post.myReaction === key ? 'default' : 'outline'}
            className="rounded-full" aria-pressed={post.myReaction === key}
            disabled={pending} onClick={() => void react(key)}>
            {icon}{label}{post.counts[key] > 0 && <span>{post.counts[key]}</span>}
          </Button>
        : post.counts[key] > 0 && <span key={key} className="inline-flex items-center gap-1.5 rounded-full bg-muted px-2.5 py-1 text-sm">
            {icon}{label} {post.counts[key]}
          </span>)}
    </div>}
    {error && <p role="alert" className="text-sm text-destructive">Couldn’t update your reaction. Try again.</p>}
  </Card>
}

export function CommunityFeedScreen({ isGuest }: { isGuest: boolean }) {
  const { results, status, loadMore } = usePaginatedQuery(anyApi.communityFeed.list, isGuest ? 'skip' : {}, { initialNumItems: 6 })
  const posts = results as FeedPost[]

  return <TabPage title="Community feed" back="/dashboard"
    actions={<a className="app-glass-circle" href={appHref('/leaderboard')} aria-label="Leaderboard"><AppIcon name="trophy" size={20} /></a>}>
    <div className="mx-auto grid w-full max-w-2xl gap-4">
      {isGuest ? <TabEmpty icon={<CommunityColorIcon />} title="Sign in to see community workouts">
        <Button render={<a href={appHref('/feed?signin=1')} />} nativeButton={false}>Sign in</Button>
      </TabEmpty> : status === 'LoadingFirstPage' ? <TabLoading rows={3} />
        : <>
          {posts.map((post) => <WorkoutPost key={post.id} post={post} />)}
          {posts.length === 0 && status === 'Exhausted' && <TabEmpty icon={<CommunityColorIcon />} title="No community workouts yet" />}
          {status !== 'Exhausted' && <Button className="justify-self-center" variant="outline" disabled={status !== 'CanLoadMore'} onClick={() => loadMore(6)}>
            {status === 'LoadingMore' ? 'Loading…' : 'Load more workouts'}
          </Button>}
        </>}
    </div>
  </TabPage>
}
