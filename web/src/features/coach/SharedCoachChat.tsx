import { convexSiteUrl as siteUrl } from '../../lib/convex-endpoints'
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { useAuthToken } from '@convex-dev/auth/react'
import { useConvex, useMutation, usePaginatedQuery, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ChatApp, createHistoryStore, type ChatAppProps, type ChatMessage, type ChatModelOption, type ChatTransport } from '@sgym/chat'
import { createSharedCoachTransport } from '../../../../shared/coach/chat-transport'
import { McpUiRenderer } from '../../components/McpUiRenderer'
import { readWebSettingsSnapshot } from '../settings/SettingControlCard'
import { CloudHistoryStore, type CloudSummary, type CloudState } from './cloud-history'
import { sharedChatScope } from './shared-coach-identity'
import { CoachEmptyState } from './CoachEmptyState'
import { useCoachWorkoutActions } from './useCoachWorkoutActions'

const noModels: ChatModelOption[] = []
const guestHistory = createHistoryStore('sgym-shared-coach-v1:guest')
const signedOutTransport: ChatTransport = { stream: async () => { throw new Error('Sign in to use Coach.') } }

/** Runs Coach with the signed-in account's Convex identity. */
export function SharedCoachChat(props: ChatAppProps) {
  const token = useAuthToken()
  const me = useQuery(anyApi.users.me, token ? {} : 'skip') as { _id: string; name?: string | null; gender?: string | null; isPrivate?: boolean | null } | null | undefined
  const trainingSetupData = useQuery(anyApi.coachMemory.trainingSetup, token ? {} : 'skip') as { answers?: Record<string, string | undefined> } | null | undefined
  const models = useQuery(anyApi.coachModels.listAllowed, token ? {} : 'skip') as ChatModelOption[] | undefined
  const convex = useConvex()
  const [customAccess, setCustomAccess] = useState<{ token: string; allowed: boolean } | null>(null)
  useEffect(() => {
    if (!token) return
    let active = true
    void convex.query(anyApi.coachModels.customModelAccess, {}).then(
      allowed => { if (active) setCustomAccess({ token, allowed: allowed === true }) },
      () => { if (active) setCustomAccess({ token, allowed: false }) },
    )
    return () => { active = false }
  }, [convex, token])
  const customModels = customAccess?.token === token ? customAccess.allowed : undefined
  const scope = siteUrl ? sharedChatScope(siteUrl, token, me?._id) : null
  if (!token) return <ChatApp {...props} renderEmpty={send => <CoachEmptyState send={send} />} historyStore={guestHistory} modelOptions={noModels}
    transport={signedOutTransport} imagesEnabled={false} />
  if (!scope || !models || customModels === undefined || !siteUrl) {
    const pendingPage = props.chatVisible
      ? <div role="status" className="grid min-h-svh content-center justify-items-center gap-2 p-6 text-center text-muted-foreground">
        <p>{!siteUrl ? 'Coach is not configured for this environment.' : me === undefined || models === undefined || customModels === undefined ? 'Preparing your Coach…' : 'Your session changed. Reload to open Coach.'}</p>
        {me !== undefined && models !== undefined && !scope && <button type="button" className="underline" onClick={() => window.location.reload()}>Reload</button>}
      </div>
      : props.page
    return <ChatApp {...props} renderEmpty={send => <CoachEmptyState send={send} />} page={pendingPage} chatVisible={false} historyStore={guestHistory}
      modelOptions={noModels} transport={signedOutTransport} imagesEnabled={false} />
  }
  return <ReadySharedCoachChat key={scope} {...props} siteUrl={siteUrl} token={token} models={models} customModels={customModels} ownerId={me!._id} me={me} trainingSetup={trainingSetupData?.answers} />
}

function ReadySharedCoachChat({ ownerId, me, trainingSetup, siteUrl, token, models, customModels, ...props }: ChatAppProps & {
  customModels: boolean; ownerId: string; me: { _id: string; name?: string | null; gender?: string | null; isPrivate?: boolean | null } | null | undefined; trainingSetup?: Record<string, string | undefined>; siteUrl: string; token: string; models: ChatModelOption[]
}) {
  const convex = useConvex()
  const nextReadPrewarmAt = useRef(0)
  const prewarmCoachReads = useCallback(() => {
    const now = performance.now()
    if (now < nextReadPrewarmAt.current) return
    nextReadPrewarmAt.current = now + 30_000
    void convex.action(anyApi.coach.prewarm, {}).catch(() => {})
  }, [convex])
  const coachVisible = props.chatVisible ?? !props.page
  useEffect(() => {
    if (coachVisible) prewarmCoachReads()
  }, [coachVisible, prewarmCoachReads])
  const actions = useCoachWorkoutActions(false)
  const remove = useMutation(anyApi.sharedCoach.remove)
  const cancel = useMutation(anyApi.sharedCoach.cancel)
  const historyStore = useMemo(() => new CloudHistoryStore(ownerId, id => remove({ clientId: id }), id => cancel({ clientId: id })), [ownerId, remove, cancel])
  const activeId = props.pathname?.match(/\/(?:chat|coach-embed)\/([\da-f-]{36})\/?$/i)?.[1]
  const threads = usePaginatedQuery(anyApi.sharedCoach.list, {}, { initialNumItems: 50 })
  const messages = usePaginatedQuery(anyApi.sharedCoach.messages, activeId ? { clientId: activeId } : 'skip', { initialNumItems: 50 })
  const state = useQuery(anyApi.sharedCoach.state, activeId ? { clientId: activeId } : 'skip') as CloudState | undefined
  useLayoutEffect(() => { historyStore.setActive(activeId) }, [historyStore, activeId])
  useLayoutEffect(() => { historyStore.receiveList(threads.results as CloudSummary[]) }, [historyStore, threads.results])
  useLayoutEffect(() => {
    if (activeId && state) historyStore.receiveMessages(activeId, messages.results as (ChatMessage & { scopeUserId: string })[], state)
  }, [historyStore, activeId, messages.results, state])
  const transport = useMemo(() => createSharedCoachTransport({
    siteUrl,
    getToken: async () => token,
    allowedModels: models,
    allowCustomModels: customModels,
    getContext: () => JSON.stringify({
      workout: actions.sessionContext ?? null,
      appSettings: readWebSettingsSnapshot(me, trainingSetup),
    }),
  }), [siteUrl, token, models, customModels, actions.sessionContext, me, trainingSetup])
  const renderReply = (message: ChatMessage, streaming: boolean) => <div className="assistant-markdown space-y-3">
    <McpUiRenderer content={message.content} streaming={streaming} mentions={props.mentions}
      onAddExercise={streaming ? undefined : actions.addExercise}
      onImportPlan={streaming ? undefined : actions.importPlan}
      hasActiveWorkout={actions.hasActiveWorkout}
      onOpenSession={actions.openSession}
      onSelectExercise={streaming ? undefined : actions.selectExercise} />
  </div>
  const notice = <div className="flex flex-wrap items-center justify-center gap-3">
    {actions.notice && <span>{actions.notice}</span>}
    {threads.status === 'CanLoadMore' && <button type="button" className="underline" onClick={() => threads.loadMore(50)}>Load older chats</button>}
    {messages.status === 'CanLoadMore' && <button type="button" className="underline" onClick={() => messages.loadMore(50)}>Load earlier messages</button>}
  </div>
  return <ChatApp {...props} renderEmpty={send => <CoachEmptyState send={send} />} onComposerActivity={prewarmCoachReads} transport={transport} historyStore={historyStore} retryEnabled={false}
    modelOptions={models} customModelsEnabled={customModels} imagesEnabled={false} filesEnabled renderReply={renderReply} notice={actions.notice || threads.status === 'CanLoadMore' || messages.status === 'CanLoadMore' ? notice : undefined} />
}
