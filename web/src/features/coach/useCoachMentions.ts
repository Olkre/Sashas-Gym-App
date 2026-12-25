import { useMemo } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import type { MentionFinder } from '@sgym/chat'
import { mentionFinder, mentionIndex, type MentionExercise } from './coach-mention-badges'
import './coach-exercise-composer.css'

/**
 * The composer's exercise, muscle and equipment chips, for drawing in sent
 * messages and Coach replies. Undefined until the catalog loads.
 */
export function useCoachMentions(enabled: boolean): MentionFinder | undefined {
  const catalog = useQuery(anyApi.exercises.listAllExercisesWithCategoriesAndActivations, enabled ? {} : 'skip') as MentionExercise[] | undefined
  const me = useQuery(anyApi.users.me, enabled ? {} : 'skip') as { gender?: string } | null | undefined
  const anatomy = me?.gender === 'female' ? 'female' : 'male'
  return useMemo(() => catalog ? mentionFinder(mentionIndex(catalog, anatomy)) : undefined, [catalog, anatomy])
}
