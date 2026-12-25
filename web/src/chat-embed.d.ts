/**
 * The chat app lives in ../chat and is type-checked there (its "@/" alias
 * points at chat/src). The web app only sees this surface, resolved by the
 * chat-embed plugin in vite.config.ts.
 */
declare module '@sgym/chat' {
  import type { ReactNode, JSX } from 'react'

  export type ChatModelOption = import('../../chat/src/lib/models').ChatModelOption
  export type HistoryStore = import('../../chat/src/lib/history').HistoryStore
  export function createHistoryStore(key: string): HistoryStore
  export type ComposerInputProps = import('../../chat/src/lib/composer-input').ComposerInputProps
  export type MentionFinder = import('../../chat/src/lib/mentions').MentionFinder
  export type MentionSpan = import('../../chat/src/lib/mentions').MentionSpan
  export function rehypeMentions(find: MentionFinder): () => (tree: import('hast').Root) => void
  export function MentionText(props: { text: string; find?: MentionFinder }): JSX.Element
  export type ChatAppProps = {
    onComposerActivity?: () => void
    composerInput?: import('react').ComponentType<ComposerInputProps>
    mentions?: MentionFinder
    transport?: ChatTransport
    historyStore?: HistoryStore
    modelOptions?: readonly ChatModelOption[]
    /** Shows the "Other model ID" field (admin accounts only). */
    customModelsEnabled?: boolean
    imagesEnabled?: boolean
    /** CSV and text files, sent as text after the message (as on iOS). */
    filesEnabled?: boolean
    retryEnabled?: boolean
    notice?: ReactNode
    prompt?: { id: string; text: string }
    onPromptSent?: () => void
    renderEmpty?: (send: (prompt: string) => void) => ReactNode
    renderReply?: (message: ChatMessage, streaming: boolean) => ReactNode
    presentation?: 'app' | 'embedded'
    nav?: ReactNode
    footerNav?: ReactNode
    brand?: string
    page?: ReactNode
    chatVisible?: boolean
    pathname?: string
  }
  export function ChatApp(props?: ChatAppProps): JSX.Element

  export type ChatTransport = import('../../chat/src/lib/transport').ChatTransport
  export type ChatRequest = import('../../chat/src/lib/transport').ChatRequest
  export type WarmCatalog = import('../../chat/src/lib/transport').WarmCatalog
  export type ChatMessage = import('../../chat/src/lib/message').ChatMessage
  export type ChatEvent = import('../../chat/src/lib/sse').ChatEvent

  export type ChatHost = {
    addWorkoutToSession?: (workout: import('../../chat/src/lib/sse').WorkoutSession) => Promise<void>
    basePath: string
    apiBase: string
    navigate: (path: string, options: { replace: boolean }) => void
    headers: () => Record<string, string>
    transport?: ChatTransport
  }
  export function configureChatHost(next: Partial<ChatHost>): void

  type Theme = 'dark' | 'light' | 'system'
  export function ThemeProvider(props: {
    children: ReactNode
    defaultTheme?: Theme
    storageKey?: string
    disableTransitionOnChange?: boolean
  }): JSX.Element
  export function useTheme(): { theme: Theme; setTheme: (theme: Theme) => void }

  export function SidebarNavLink(props: {
    href: string
    icon: ReactNode
    activeIcon?: ReactNode
    label: string
    active?: boolean
  }): JSX.Element
  type IconComponent = (props: { className?: string }) => JSX.Element
  export const DashboardIcon: IconComponent
  export const SessionsIcon: IconComponent
  export const PlansIcon: IconComponent
  export const ExercisesIcon: IconComponent
  export const CommunityIcon: IconComponent
  export const SettingsIcon: IconComponent
  export function SidebarTrigger(props: { className?: string }): JSX.Element
  export function useSidebar(): {
    state: 'expanded' | 'collapsed'
    open: boolean
    setOpen: (open: boolean) => void
    openMobile: boolean
    setOpenMobile: (open: boolean) => void
    isMobile: boolean
    toggleSidebar: () => void
  }
}

declare module '@sgym/chat/theme' {
  import type { ReactNode, JSX } from 'react'

  type Theme = 'dark' | 'light' | 'system'
  export function ThemeProvider(props: {
    children: ReactNode
    defaultTheme?: Theme
    storageKey?: string
    disableTransitionOnChange?: boolean
  }): JSX.Element
  export function useTheme(): { theme: Theme; setTheme: (theme: Theme) => void }
}

declare module '@sgym/chat/host' {
  export type ChatHost = import('@sgym/chat').ChatHost
  export function configureChatHost(next: Partial<ChatHost>): void
}
