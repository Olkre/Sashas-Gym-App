import type { ComponentType, SVGProps } from "react"
import { useId } from "react"
import {
  ArrowBendDownLeftIcon,
  ArrowCounterClockwiseIcon,
  ArrowDownIcon as PhArrowDown,
  ArrowUpIcon as PhArrowUp,
  ArrowsOutSimple as PhArrowsOutSimple,
  BackspaceIcon as PhBackspace,
  BarbellIcon,
  BrainIcon as PhBrain,
  CalendarDotsIcon,
  CaretDownIcon,
  CaretRightIcon,
  CaretUpIcon,
  ChartLineUpIcon,
  ChatCircleIcon,
  ChatTeardropTextIcon,
  CheckIcon as PhCheck,
  ClockIcon as PhClock,
  CopyIcon as PhCopy,
  DownloadSimple as PhDownloadSimple,
  MagnifyingGlassIcon,
  MoonIcon as PhMoon,
  PlusCircleIcon,
  PlusIcon as PhPlus,
  PencilSimpleLineIcon,
  PencilSimpleIcon,
  PlugIcon as PhPlug,
  PulseIcon,
  SidebarSimpleIcon,
  StopIcon,
  SunIcon as PhSun,
  TargetIcon as PhTarget,
  TrashIcon,
  TrophyIcon as PhTrophy,
  WarningCircleIcon,
  WifiHighIcon,
  WrenchIcon as PhWrench,
  ClipboardTextIcon,
  GearSixIcon,
  SquaresFourIcon,
  UsersThreeIcon,
  XIcon as PhX,
  type IconProps,
  type IconWeight,
} from "@phosphor-icons/react"

/*
 * App icons, in an SF Symbols-like style: objects are filled glyphs, while
 * arrows, chevrons, checks and crosses stay as bold strokes (filled versions
 * of those read as blobs at small sizes). Names match the Lucide ones they
 * replaced. Sizing still comes from classes like `size-4`.
 */
function preset(Icon: ComponentType<IconProps>, weight: IconWeight) {
  function AppIcon(props: IconProps) {
    return <Icon size={24} weight={weight} aria-hidden {...props} />
  }
  AppIcon.displayName = `${Icon.displayName ?? "Icon"}(${weight})`
  return AppIcon
}

const fill = (Icon: ComponentType<IconProps>) => preset(Icon, "fill")
const bold = (Icon: ComponentType<IconProps>) => preset(Icon, "bold")

// Filled glyphs
export const ActivityIcon = fill(PulseIcon)
export const BrainIcon = fill(PhBrain)
export const CalendarIcon = fill(CalendarDotsIcon)
export const ChartNoAxesCombinedIcon = fill(ChartLineUpIcon)
export const CircleAlertIcon = fill(WarningCircleIcon)
export const ClockIcon = fill(PhClock)
export const CopyIcon = fill(PhCopy)
export const DumbbellIcon = fill(BarbellIcon)
export const MessageSquareIcon = fill(ChatCircleIcon)
export const MessageSquareReplyIcon = fill(ChatTeardropTextIcon)
export const MoonIcon = fill(PhMoon)
export const PanelLeftCloseIcon = fill(SidebarSimpleIcon)
export const PanelLeftIcon = fill(SidebarSimpleIcon)
export const PanelLeftOpenIcon = fill(SidebarSimpleIcon)
export const PenLineIcon = fill(PencilSimpleLineIcon)
export const PencilIcon = fill(PencilSimpleIcon)
export const PlugIcon = fill(PhPlug)
export const SquareIcon = fill(StopIcon)
export const SquarePenIcon = fill(PlusCircleIcon)

export function ChatPlusIcon({ colored = false, ...props }: SVGProps<SVGSVGElement> & { colored?: boolean }) {
  const id = useId()
  const bubble = "M12 2.5a9.5 9.5 0 0 1 9.5 9.5 9.5 9.5 0 0 1-13.4 8.66L3 22l1.34-5.1A9.5 9.5 0 0 1 12 2.5Z"
  const plus = "M11 8v3H8v2h3v3h2v-3h3v-2h-3V8Z"
  return <svg viewBox="0 0 24 24" aria-hidden="true" {...props}>
    {colored ? <>
      <defs>
        <linearGradient id={`${id}-chat`} x1="0" y1="0" x2="0" y2="1">
          <stop stopColor="#8acfff" /><stop offset="0.45" stopColor="#4296ed" /><stop offset="1" stopColor="#2867cf" />
        </linearGradient>
      </defs>
      <path d={bubble} fill={`url(#${id}-chat)`} />
      <path d="M6 8a7.25 7.25 0 0 1 10-3" fill="none" stroke="#fff" strokeOpacity="0.4" strokeWidth="0.8" strokeLinecap="round" />
      <path d={plus} fill="#fff" />
    </> : <path d={`${bubble}${plus}`} fill="currentColor" fillRule="evenodd" />}
  </svg>
}
export const SunIcon = fill(PhSun)

/** Colored theme glyphs share the sidebar's soft light and metallic shading. */
export function MoonColorIcon(props: SVGProps<SVGSVGElement>) {
  const id = useId()
  return <svg viewBox="0 0 24 24" aria-hidden="true" {...props}>
    <defs>
      <linearGradient id={`${id}-moon`} x1="0" y1="0" x2="0.7" y2="1">
        <stop stopColor="#becfff" /><stop offset="1" stopColor="#6879d8" />
      </linearGradient>
      <linearGradient id={`${id}-star`} x1="0" y1="0" x2="0" y2="1">
        <stop stopColor="#ffe7a2" /><stop offset="1" stopColor="#e7ae42" />
      </linearGradient>
      <filter id={`${id}-shadow`} x="-20%" y="-20%" width="140%" height="150%">
        <feDropShadow dy="0.6" stdDeviation="0.5" floodOpacity="0.18" />
      </filter>
    </defs>
    <g filter={`url(#${id}-shadow)`}>
      <path d="M10.5 2.5a9.5 9.5 0 1 0 11 11A7.5 7.5 0 0 1 10.5 2.5Z" fill={`url(#${id}-moon)`} />
      <path d="M7.75 4.5a8 8 0 0 0-2.5 10" fill="none" stroke="#fff" strokeOpacity="0.35" strokeWidth="0.8" strokeLinecap="round" />
      <path d="M18 2c.5 2.2 1 2.7 3.2 3.2C19 5.7 18.5 6.2 18 8.4c-.5-2.2-1-2.7-3.2-3.2C17 4.7 17.5 4.2 18 2Z" fill={`url(#${id}-star)`} />
    </g>
  </svg>
}

export function SunColorIcon(props: SVGProps<SVGSVGElement>) {
  const id = useId()
  return <svg viewBox="0 0 24 24" aria-hidden="true" {...props}>
    <defs>
      <radialGradient id={`${id}-sun`} cx="0.35" cy="0.25" r="0.8">
        <stop stopColor="#ffeaa0" /><stop offset="0.55" stopColor="#ffc54b" /><stop offset="1" stopColor="#e99a23" />
      </radialGradient>
      <filter id={`${id}-shadow`} x="-20%" y="-20%" width="140%" height="150%">
        <feDropShadow dy="0.6" stdDeviation="0.5" floodOpacity="0.18" />
      </filter>
    </defs>
    <g filter={`url(#${id}-shadow)`}>
      <path d="M12 2v2m0 16v2M2 12h2m16 0h2M4.9 4.9l1.4 1.4m11.4 11.4 1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" fill="none" stroke="#e9b14d" strokeWidth="2" strokeLinecap="round" />
      <circle cx="12" cy="12" r="5.5" fill={`url(#${id}-sun)`} />
      <path d="M8.5 10a4 4 0 0 1 5-1.8" fill="none" stroke="#fff" strokeOpacity="0.45" strokeWidth="0.8" strokeLinecap="round" />
    </g>
  </svg>
}
export const TargetIcon = fill(PhTarget)
export const Trash2Icon = fill(TrashIcon)
export const TrophyIcon = fill(PhTrophy)
export const WifiIcon = fill(WifiHighIcon)
export const WrenchIcon = fill(PhWrench)

// App sections (the web app's sidebar), same filled style.
export const DashboardIcon = fill(SquaresFourIcon)
export const SessionsIcon = fill(CalendarDotsIcon)
export const PlansIcon = fill(ClipboardTextIcon)
export const ExercisesIcon = fill(BarbellIcon)
export const CommunityIcon = fill(UsersThreeIcon)
export const SettingsIcon = fill(GearSixIcon)

// Bold strokes
export const ArrowDownIcon = bold(PhArrowDown)
export const ArrowUpIcon = bold(PhArrowUp)
export const DownloadIcon = bold(PhDownloadSimple)
export const Maximize2Icon = bold(PhArrowsOutSimple)
export const CheckIcon = bold(PhCheck)
export const ChevronDownIcon = bold(CaretDownIcon)
export const ChevronRightIcon = bold(CaretRightIcon)
export const ChevronUpIcon = bold(CaretUpIcon)
export const PlusIcon = bold(PhPlus)
export const BackspaceIcon = fill(PhBackspace)
export const CornerDownLeftIcon = bold(ArrowBendDownLeftIcon)
export const RotateCcwIcon = bold(ArrowCounterClockwiseIcon)
export const SearchIcon = bold(MagnifyingGlassIcon)
export const XIcon = bold(PhX)

/** Compact body silhouette for muscle and body-map tools. */
export function BodySilhouetteIcon(props: SVGProps<SVGSVGElement>) {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" {...props}>
      <circle cx="12" cy="3.5" r="2.25" />
      <path d="M9 7h6c1 0 1.6.6 1.9 1.5l2 6a1.1 1.1 0 0 1-2.1.7L15 10v5l1.1 6.2a1.25 1.25 0 0 1-2.4.5L12 16l-1.7 5.7a1.25 1.25 0 0 1-2.4-.5L9 15v-5l-1.8 5.2a1.1 1.1 0 0 1-2.1-.7l2-6C7.4 7.6 8 7 9 7Z" />
    </svg>
  )
}

/** A lifter bending over a barbell, legible at tool-row sizes. */
export function DeadliftIcon(props: SVGProps<SVGSVGElement>) {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.25"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      {...props}
    >
      <circle cx="14" cy="4" r="2" fill="currentColor" stroke="none" />
      <path d="m12 8-5 4-3 8h3m0-8 4 4-2 5h3m0-13 4 8M11 18h11m-10-2v4m8-4v4" />
    </svg>
  )
}
