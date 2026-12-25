import { StateField } from '@codemirror/state'
import { closeHoverTooltips, Decoration, EditorView, hoverTooltip, keymap, tooltips } from '@codemirror/view'
import { appHref } from '../../app-paths'
import { resolveExerciseIconFile } from '../../components/ExerciseIcon'
import { MUSCLE_MAP, MUSCLE_MAP_CATEGORIES, MUSCLE_NAME_ALIASES, resolveMuscleMapIds } from '../../components/muscle-usage-types'
import { generatedExerciseIconUrl } from '../../exercise-icon-url'
import type { CatalogExercise } from '../sessions/workout-session'
import { createMentionMatcher, normalizeMention } from './coach-mention-matching'
import { mentionCompletion, type MentionCompletion } from './coach-mention-complete'
import { createMentionPreview, type MentionPreview, type RelatedExercises } from './coach-mention-preview'
import { muscleThumbnails, type BodyAnatomy } from './coach-muscle-thumbnail'

export type MentionExercise = CatalogExercise & { description?: string | null }

const muscleAliases: Record<string, string> = {
  pecs: 'chest',
  pectorals: 'chest',
  delts: 'shoulders',
  deltoids: 'shoulders',
  bicep: 'biceps',
  tricep: 'triceps',
  hamstring: 'hamstrings',
  forearm: 'forearms',
  trapezius: 'traps',
}

/** `type` and `match` pick the catalog exercises shown on the equipment hover card. */
const equipment: Array<{ icon: string; names: string[]; type?: string; match?: RegExp }> = [
  { icon: 'barbell', names: ['barbell', 'barbells', 'EZ bar', 'EZ-bar', 'trap bar'], type: 'barbell', match: /barbell|\bez[- ]?bar|trap bar/i },
  { icon: 'dumbbell', names: ['dumbbell', 'dumbbells'], type: 'dumbbell', match: /dumbbell/i },
  { icon: 'kettlebell', names: ['kettlebell', 'kettlebells'], match: /kettlebell/i },
  { icon: 'bench', names: ['bench', 'benches', 'flat bench', 'incline bench', 'adjustable bench'], match: /bench/i },
  { icon: 'cable', names: ['cable', 'cables', 'cable machine', 'cable machines'], type: 'cable', match: /cable/i },
  { icon: 'smithmachine', names: ['Smith machine', 'Smith machines'], type: 'smith', match: /smith/i },
  { icon: 'machine', names: ['machine', 'machines', 'weight machine', 'weight machines'], type: 'machine', match: /machine/i },
  { icon: 'pullupbar', names: ['pull-up bar', 'pull up bar', 'pullup bar'], match: /pull[- ]?ups?\b|chin[- ]?ups?\b/i },
  { icon: 'dipstation', names: ['dip station', 'dip bars'], match: /\bdips?\b/i },
]

/** Computed on first hover only, then cached. */
function lazy<T>(compute: () => T) {
  let value: T | undefined
  return () => (value ??= compute())
}

const RELATED_LIMIT = 3

const titleCase = (name: string) => name.charAt(0).toUpperCase() + name.slice(1)

export type MentionIndex = ReturnType<typeof buildMentionIndex>

const indexCache = new WeakMap<MentionExercise[], Partial<Record<BodyAnatomy, MentionIndex>>>()
const emptyCatalog: MentionExercise[] = []

/**
 * Names Coach draws as chips: catalog exercises, muscles and equipment.
 * Built once for each catalog snapshot, so the composer and the message list share it.
 */
export function mentionIndex(catalog: MentionExercise[] | undefined, anatomy: BodyAnatomy): MentionIndex {
  const key = catalog ?? emptyCatalog
  const byAnatomy = indexCache.get(key) ?? {}
  indexCache.set(key, byAnatomy)
  return (byAnatomy[anatomy] ??= buildMentionIndex(key, anatomy))
}

/** The chip's class and icon, shared by the composer and sent messages. */
export const mentionChipClass = (mention: MentionPreview) => `coach-mention-badge coach-${mention.kind}-badge`
export const mentionChipStyle = (mention: MentionPreview) => ({ '--mention-icon': `url(${JSON.stringify(mention.image)})` })

/** Finds chips in message text for the chat's user bubbles and replies. */
export function mentionFinder(index: MentionIndex) {
  return (text: string) => index.findMentions(text).map(({ from, to, value }) => ({
    from,
    to,
    className: mentionChipClass(value),
    style: mentionChipStyle(value),
  }))
}

function buildMentionIndex(catalog: MentionExercise[], anatomy: BodyAnatomy) {
  const badges = new Map<string, MentionPreview>()
  const completions: MentionCompletion[] = []
  const completionRank = { exercise: 0, muscle: 1, equipment: 2 } as const
  function addBadge(name: string, mention: MentionPreview) {
    const key = normalizeMention(name)
    if (!key || !mention.image || badges.has(key)) return
    badges.set(key, mention)
    completions.push({ text: name.trim(), rank: completionRank[mention.kind] })
  }

  const exercises = catalog.filter(exercise => !exercise.isArchived)
  const iconOf = (exercise: MentionExercise) => generatedExerciseIconUrl(exercise.icon)
    ?? appHref(`/exercise-icons/${resolveExerciseIconFile(exercise)}.svg`)
  for (const exercise of exercises) {
    addBadge(exercise.name, { kind: 'exercise', name: exercise.name, image: iconOf(exercise), exercise })
  }

  const byShortName = (a: MentionExercise, b: MentionExercise) => a.name.length - b.name.length || a.name.localeCompare(b.name)
  const muscleIdCache = new Map<string, number[]>()
  const muscleIds = (name: string) => muscleIdCache.get(name) ?? muscleIdCache.set(name, resolveMuscleMapIds(name)).get(name)!
  const relatedToMuscle = (ids: number[]) => lazy((): RelatedExercises => {
    const hits = exercises
      .map(exercise => ({
        exercise,
        percent: Math.max(0, ...exercise.muscleActivations
          .filter(activation => muscleIds(activation.muscleName).some(id => ids.includes(id)))
          .map(activation => activation.activationPercent)),
      }))
      .filter(hit => hit.percent > 0)
      .sort((a, b) => b.percent - a.percent || byShortName(a.exercise, b.exercise))
    return {
      total: hits.length,
      items: hits.slice(0, RELATED_LIMIT).map(({ exercise, percent }) => ({ id: exercise.id, name: exercise.name, image: iconOf(exercise), percent })),
    }
  })

  const thumbnail = muscleThumbnails(anatomy)
  const muscleNames = [
    ...Object.values(MUSCLE_MAP),
    ...Object.keys(MUSCLE_MAP_CATEGORIES),
    ...Object.keys(MUSCLE_NAME_ALIASES),
    ...Object.keys(muscleAliases),
  ]
  const musclePreviews = new Map<string, MentionPreview>()
  for (const name of muscleNames) {
    const canonical = muscleAliases[name] ?? MUSCLE_NAME_ALIASES[name] ?? name
    const key = normalizeMention(canonical)
    const preview = musclePreviews.get(key) ?? {
      kind: 'muscle',
      name: titleCase(canonical),
      image: thumbnail(resolveMuscleMapIds(canonical)),
      related: relatedToMuscle(resolveMuscleMapIds(canonical)),
    }
    musclePreviews.set(key, preview)
    addBadge(name, preview)
  }

  for (const { icon, names, type, match } of equipment) {
    const related = lazy((): RelatedExercises => {
      const hits = exercises.filter(exercise => exercise.exerciseType === type || match?.test(exercise.name)).sort(byShortName)
      return { total: hits.length, items: hits.slice(0, RELATED_LIMIT).map(exercise => ({ id: exercise.id, name: exercise.name, image: iconOf(exercise) })) }
    })
    const preview = { kind: 'equipment', name: titleCase(names[0]), image: appHref(`/exercise-icons/${icon}.svg`), related } as const
    for (const name of names) addBadge(name, preview)
  }

  return { completions, findMentions: createMentionMatcher(badges), mentions: new Set(badges.values()) }
}

export function mentionBadges({ completions, findMentions, mentions }: MentionIndex) {
  const marks = new Map<MentionPreview, Decoration>()
  for (const mention of mentions) {
    marks.set(mention, Decoration.mark({
      class: mentionChipClass(mention),
      attributes: { style: `--mention-icon: ${mentionChipStyle(mention)['--mention-icon']}` },
    }))
  }

  const ranges = StateField.define({
    create: state => findMentions(state.doc.toString()),
    update: (previous, transaction) => transaction.docChanged ? findMentions(transaction.newDoc.toString()) : previous,
    provide: field => EditorView.decorations.from(field, matches =>
      Decoration.set(matches.map(({ from, to, value }) => marks.get(value)!.range(from, to))),
    ),
  })

  const preview = hoverTooltip((view, pos, side) => {
    const match = view.state.field(ranges).find(({ from, to }) =>
      (pos > from || (pos === from && side > 0)) && (pos < to || (pos === to && side < 0)),
    )
    return match ? {
      pos: match.from,
      end: match.to,
      above: true,
      create: tooltipView => createMentionPreview(match.value, tooltipView, match.from),
    } : null
  }, { hideOnChange: true, hoverTime: 180 })

  return [
    ranges,
    preview,
    mentionCompletion(completions),
    tooltips({ parent: document.body }),
    keymap.of([{
      key: 'Escape',
      run(view) {
        if (!view.state.field(preview.active).length) return false
        view.dispatch({ effects: closeHoverTooltips })
        return true
      },
    }]),
  ]
}
