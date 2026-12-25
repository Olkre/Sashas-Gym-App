import type { ReactNode } from 'react'
import { Calendar, CalendarCheck, CalendarClock, CalendarPlus, Crown, Library, Medal, Mountain, Package, Weight } from 'lucide-react'
import { appHref } from '../../app-paths'
import { AppIcon } from '../../components/icons/AppIcon'
import { cn } from '../../lib/utils'
import type { BadgeStatus } from './badges'
import './badges.css'

const liftIcons: Record<string, string> = { bench: 'benchpress', squat: 'squat', deadlift: 'barbell', overhead_press: 'overheadpress' }

/** Web stand-ins for the badge's SF Symbol. */
function BadgeIcon({ icon, lift }: { icon: string; lift?: string }): ReactNode {
  if (lift && liftIcons[lift]) {
    const source = `url("${appHref(`/exercise-icons/${liftIcons[lift]}.svg`)}") center / contain no-repeat`
    return <span className="badge-medal-lift" style={{ mask: source, WebkitMask: source }} />
  }
  if (icon.startsWith('trophy')) return <AppIcon name="trophy" size={24} />
  if (icon.startsWith('flame')) return <AppIcon name="flame" size={26} />
  if (icon.startsWith('bolt')) return <AppIcon name="bolt" size={26} />
  if (icon.startsWith('square.stack')) return <AppIcon name="layers" size={26} />
  if (icon.startsWith('dumbbell') || icon.startsWith('figure')) return <AppIcon name="dumbbell" size={26} />
  const Icon = icon.startsWith('crown') ? Crown
    : icon.startsWith('calendar.badge.checkmark') ? CalendarCheck
      : icon.startsWith('calendar.badge.plus') ? CalendarPlus
        : icon.startsWith('calendar.badge.clock') ? CalendarClock
          : icon.startsWith('calendar') ? Calendar
            : icon.startsWith('scalemass') ? Weight
              : icon.startsWith('mountain') ? Mountain
                : icon.startsWith('books') ? Library
                  : icon.startsWith('shippingbox') ? Package
                    : Medal
  return <Icon size={24} strokeWidth={2.4} />
}

/** iOS `BadgeMedallion`: a spun-metal disc in the category's color, or a flat gray one while locked. */
export function BadgeMedallion({ badge, className }: { badge: Pick<BadgeStatus, 'category' | 'icon' | 'lift' | 'earned'>; className?: string }) {
  return <span className={cn('badge-medal', `is-${badge.category}`, !badge.earned && 'is-locked', className)} aria-hidden="true">
    <BadgeIcon icon={badge.icon} lift={badge.lift} />
  </span>
}
