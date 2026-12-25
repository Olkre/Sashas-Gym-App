import { AppIcon } from '../../components/icons/AppIcon'
import type { CSSProperties } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ChevronRight } from 'lucide-react'
import { appHref } from '../../app-paths'
import { ExerciseIconBadge } from '../../components/ExerciseIcon'
import { HomeSectionHeader } from './HomeSections'

const api = anyApi

type UpcomingPlan = {
  id: string
  title: string
  scheduledFor: string | null
  plannedBy: string | null
  exerciseCount: number
  targetCount: number
  exercises: Array<{ exerciseId: string | null; exerciseName: string }>
}

function localDay(date = new Date()) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
}

function planDetail(plan: UpcomingPlan) {
  const exercises = `${plan.exerciseCount} exercise${plan.exerciseCount === 1 ? '' : 's'}`
  const sets = `${plan.targetCount} set${plan.targetCount === 1 ? '' : 's'}`
  return `${exercises} · ${sets}`
}

/** iOS `HomePlannedWorkoutsView`: upcoming plans from Coach and the library,
 * or a prompt to plan one with Coach. */
export function HomePlannedWorkoutsView({ isGuest = false }: { isGuest?: boolean }) {
  const plans = useQuery(api.plannedWorkouts.upcomingForHome, isGuest ? 'skip' : { limit: 5, today: localDay() }) as UpcomingPlan[] | undefined
  if (isGuest) return null
  return <section className="hm-section" aria-labelledby="hm-plans-title">
    <HomeSectionHeader id="hm-plans-title" title="Planned workouts">
      <a className="hm-glass-btn" href={appHref('/planned-workouts')}>View all</a>
    </HomeSectionHeader>
    {plans === undefined ? null : plans.length === 0
      ? <>
        <p className="hm-message is-plain">Plans from Coach and your saved workouts show up here.</p>
        <a className="hm-plan-cta hm-press hm-reveal" href={appHref('/chat')}>
          <AppIcon name="sparkles" size={26} />
          <span className="min-w-0 flex-1"><strong>Plan a workout</strong><span>Coach picks what you’re behind on this week</span></span>
          <ChevronRight className="hm-chevron" size={18} strokeWidth={2.6} />
        </a>
      </>
      : <ul className="hm-list">{plans.map((plan, index) => {
        const first = plan.exercises[0]
        const today = plan.scheduledFor === localDay()
        return <li key={plan.id} className="hm-reveal" style={{ '--i': index } as CSSProperties}>
          <a className="hm-row hm-press" href={appHref(`/planned-workouts/${encodeURIComponent(plan.id)}`)}>
            <ExerciseIconBadge className="is-small" exercise={first ? { name: first.exerciseName } : null} />
            <span className="hm-row-text">
              <span className="hm-row-title">{plan.title}</span>
              <span className="hm-row-detail">{[today ? 'Today' : null, planDetail(plan), plan.plannedBy ? `by ${plan.plannedBy}` : null].filter(Boolean).join(' · ')}</span>
            </span>
            <ChevronRight className="hm-chevron" size={16} strokeWidth={2.6} />
          </a>
        </li>
      })}</ul>}
  </section>
}
