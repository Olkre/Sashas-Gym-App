import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { AppIcon } from '../../components/icons/AppIcon'
import { Avatar, AvatarFallback, AvatarImage } from '../../components/ui/avatar'
import { isScriptedDemo } from '../demo/demo'
import { SettingsModal } from '../settings/SettingsModal'
import { firstName, partnersOf, type Partner, type PartnerExercise, type Person, type WorkoutLink } from './linked-workout'
import { SetRowView, strengthMarks, type HistoryState } from './SetRowView'
import { cleanMetrics, emptyMetrics, hasWork, metricsKind, newKey, type DraftExercise, type DraftSet, type Metrics } from '../sessions/workout-session'

type Row = DraftSet & { baseMetrics?: Metrics; baseNotes?: string }

function names(partners: Partner[]) {
  const list = partners.map(partner => firstName(partner.person))
  return list.length <= 1 ? list.join('') : `${list.slice(0, -1).join(', ')} & ${list[list.length - 1]}`
}

function PartnerAvatar({ person, fallback = 'You' }: { person?: Person | null; fallback?: string }) {
  const initials = (person?.name || fallback).trim().split(/\s+/).slice(0, 2).map(word => word[0]).join('').toUpperCase()
  return <Avatar className="linked-workout-avatar" aria-hidden="true">
    {person?.imageUrl && <AvatarImage src={person.imageUrl} alt="" />}
    <AvatarFallback>{initials}</AvatarFallback>
  </Avatar>
}

function WorkoutGroup({ label, children }: { label: string; children: ReactNode }) {
  return <section className="linked-workout-group" aria-label={label}>
    <h2>{label}</h2>
    <div className="linked-workout-rows">{children}</div>
  </section>
}

export function PartnerSidePicker({ link, exercise, partners, selected, onSelect }: {
  link?: WorkoutLink
  exercise: DraftExercise
  partners: Partner[]
  selected: string | null
  onSelect: (userId: string | null) => void
}) {
  const count = (sets: { metrics: Metrics }[]) => sets.filter(set => hasWork(set.metrics)).length
  const title = (name: string, sets: number) => sets > 0 ? name + ' · ' + sets : name
  return <div className="linked-workout-picker" role="group" aria-label="Whose sets">
    <button type="button" data-workout-side="you" aria-pressed={selected === null} onClick={() => onSelect(null)}>
      <PartnerAvatar person={link?.me} /><span>{title('You', count(exercise.sets))}</span>
    </button>
    {partners.map(({ person, exercises }) => <button key={person.userId} type="button" data-workout-side="partner" aria-pressed={selected === person.userId} onClick={() => onSelect(person.userId)}>
      <PartnerAvatar person={person} /><span>{title(firstName(person), count(exercises.find(item => item.exerciseId === exercise.exerciseId)?.sets ?? []))}</span>
    </button>)}
  </div>
}

export function LinkedWorkout({ open, onClose, sessionId, beforeLink, link, otherExercises, onOpenExercise }: {
  open: boolean
  onClose: () => void
  sessionId: string
  beforeLink: () => Promise<void>
  link?: WorkoutLink
  otherExercises: DraftExercise[]
  onOpenExercise: (key: string) => void
}) {
  const partners = partnersOf(link)
  const canInvite = link ? (link.canInvite ?? !link.invitation) : false
  const people = useQuery(anyApi.sessionInvites.candidates, open && canInvite ? {} : 'skip') as Person[] | undefined
  const invite = useMutation(anyApi.sessionInvites.invite)
  const remove = useMutation(anyApi.sessionInvites.remove)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const joinedInviteIds = useRef<Set<string>>(new Set())
  const hadLinkState = useRef<boolean | null>(null)

  useEffect(() => {
    if (link === undefined) return
    const invitationId = link.invitation?.id ?? null
    if (hadLinkState.current === false && invitationId && !joinedInviteIds.current.has(invitationId)) {
      joinedInviteIds.current.add(invitationId)
      trackEvent(ANALYTICS_EVENTS.sharedSessionJoined, {
        role: link.isHost ? 'initiator' : 'participant',
        partner_count: partners.length,
      })
    }
    hadLinkState.current = Boolean(invitationId)
  }, [link, partners.length])

  async function run(action: () => Promise<unknown>) {
    setBusy(true); setError('')
    try { await beforeLink(); await action() }
    catch (e) { setError(e instanceof Error ? e.message : 'Could not update linked workout.') }
    finally { setBusy(false) }
  }
  const invitation = link?.invitation
  function confirmInvite(person: Person) {
    const title = invitation ? `Add ${person.name}?` : `Link with ${person.name}?`
    if (!window.confirm(`${title}\n\nThis links their active workout or starts one for them. Everyone can record each other’s sets.`)) return
    void run(async () => {
      const invitationId = await invite({ sessionId, friendUserId: person.userId }) as string
      if (invitationId && !joinedInviteIds.current.has(invitationId)) {
        joinedInviteIds.current.add(invitationId)
        trackEvent(ANALYTICS_EVENTS.sharedSessionJoined, { role: 'initiator' })
      }
    })
  }
  const canRemove = link?.isHost && partners.length > 1
  return <SettingsModal open={open} onClose={onClose} title="Workout together">
    <div className="linked-workout-content">
    {link === undefined && <p className="detail-muted" role="status">Loading…</p>}
    {partners.length > 0 && <WorkoutGroup label={`Training together · ${partners.length + 1} of ${link?.maxParticipants ?? 4}`}>
      {partners.map(({ person, isHost, sessionStatus }) => <div className="linked-workout-row" key={person.userId}>
        <PartnerAvatar person={person} />
        <span className="linked-workout-copy">
          <strong>{person.name}</strong>
          <span>{isHost && 'Started this workout · '}{sessionStatus === 'active' ? 'Training' : 'Finished'}</span>
        </span>
        {canRemove && invitation && <button type="button" className="linked-workout-remove" disabled={busy} aria-label={`Remove ${person.name}`} onClick={() => void run(() => remove({ invitationId: invitation.id, userId: person.userId }))}>Remove</button>}
      </div>)}
    </WorkoutGroup>}
    {otherExercises.length > 0 && <WorkoutGroup label="Partner exercises">
      {otherExercises.map(exercise => <button className="linked-workout-row linked-workout-exercise-link" key={exercise.key} type="button" onClick={() => onOpenExercise(exercise.key)}>
        <span>{exercise.name}</span><AppIcon name="sfChevronRight" size={12} />
      </button>)}
    </WorkoutGroup>}
    {canInvite && <WorkoutGroup label={invitation ? 'Add someone' : 'Invite someone'}>
      {people === undefined ? <p className="linked-workout-row detail-muted">Loading athletes…</p> : people.length === 0
        ? <p className="linked-workout-row detail-muted">Follow each other to train together.</p>
        : people.map(person => <div className="linked-workout-row" key={person.userId}>
          <PartnerAvatar person={person} />
          <span className="linked-workout-copy"><strong>{person.name}</strong></span>
          <button type="button" className="detail-button is-secondary" disabled={busy} onClick={() => confirmInvite(person)}>{invitation ? 'Add' : 'Link workouts'}</button>
        </div>)}
    </WorkoutGroup>}
    {invitation && <button type="button" className="linked-workout-leave" disabled={busy} onClick={() => void run(() => remove({ invitationId: invitation.id }))}>
      {partners.length > 1 ? 'Leave shared workout' : `Stop linking with ${names(partners)}`}
    </button>}
    {error && <p className="detail-error" role="alert">{error}</p>}
    </div>
  </SettingsModal>
}

export function PartnerExerciseSets({ exercise, history, name, sessionId }: {
  exercise: PartnerExercise
  history: HistoryState
  name: string
  sessionId?: string
}) {
  const initialRows: Row[] = exercise.sets.map(set => ({
    key: set._id, setId: set._id, metrics: set.metrics, notes: set.notes, baseMetrics: set.metrics, baseNotes: set.notes,
  }))
  const [draft, setDraft] = useState<{ rows: Row[]; originalIds: string[] } | null>(null)
  const [expanded, setExpanded] = useState<string | null>(null)
  const [focus, setFocus] = useState<'reps' | 'weight' | undefined>()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const save = useMutation(anyApi.sessionInvites.savePartnerSets)
  const rows = draft?.rows ?? initialRows
  const kind = metricsKind(exercise.exerciseType)
  const marks = useMemo(() => strengthMarks(history.entries), [history.entries])

  function update(change: (rows: Row[]) => Row[]) {
    if (busy) return
    setDraft(current => ({
      rows: change(current?.rows ?? initialRows),
      originalIds: current?.originalIds ?? exercise.sets.map(set => set._id),
    }))
  }

  function add(copy?: Row) {
    const row = { key: newKey(), metrics: copy?.metrics ?? emptyMetrics(kind), notes: copy?.notes }
    update(items => [...items, row])
    setExpanded(row.key)
    setFocus(undefined)
  }

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!sessionId || !draft || isScriptedDemo || busy) return
    setBusy(true)
    setError('')
    try {
      await save({
        sessionId,
        sessionExerciseId: exercise._id,
        sets: rows.map(row => ({
          clientSetId: row.key,
          ...(row.setId ? { setId: row.setId } : {}),
          metrics: cleanMetrics(row.metrics, kind),
          ...(row.notes != null ? { notes: row.notes } : {}),
          ...(row.baseMetrics ? { baseMetrics: row.baseMetrics } : {}),
          ...(row.baseNotes != null ? { baseNotes: row.baseNotes } : {}),
        })),
        removedSetIds: draft.originalIds.filter(id => !rows.some(row => row.setId === id)),
      })
      setDraft(null)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not save partner sets.')
    } finally {
      setBusy(false)
    }
  }

  return <form onSubmit={submit} className="linked-workout-set-editor">
    <fieldset disabled={busy} aria-label={`${name}’s sets`}>
      {rows.map((row, index) => <SetRowView
        key={row.key}
        set={row}
        exerciseId={exercise.exerciseId}
        exerciseType={exercise.exerciseType}
        index={index}
        kind={kind}
        marks={marks}
        expanded={expanded === row.key}
        focus={expanded === row.key ? focus : undefined}
        onToggle={(open, field) => { setExpanded(open ? row.key : null); setFocus(field) }}
        onChange={change => update(items => items.map(item => item.key === row.key ? { ...item, ...change(item) } : item))}
        onCopy={() => add(row)}
        onRemove={() => update(items => items.filter(item => item.key !== row.key))}
      />)}
      <button type="button" className="session-add-set" onClick={() => add()}><span className="session-add-set-icon"><AppIcon name="sfPlus" size={18} /></span>Add set for {name}</button>
    </fieldset>
    {error && <p role="alert" className="detail-error">{error}</p>}
    {draft && !isScriptedDemo && <div className="detail-action-row">
      <button className="detail-button" disabled={busy}>{busy ? 'Saving…' : 'Save partner sets'}</button>
      <button type="button" className="detail-button is-secondary" disabled={busy} onClick={() => { setDraft(null); setError('') }}>Cancel</button>
    </div>}
  </form>
}
