/*
 * Entry for hosts that embed the chat (the SGym web app at /app/chat).
 * The host owns routing and theme storage; see lib/host.ts. Hosts import
 * src/index.css into their own Tailwind build (one build, one cascade).
 */

export { App as ChatApp, type AppProps as ChatAppProps } from "./App"
export { configureChatHost, type ChatHost } from "@/lib/host"
export { ThemeProvider, useTheme } from "@/components/theme-provider"
export { SidebarNavLink } from "@/components/chat-sidebar"
export { SidebarTrigger, useSidebar } from "@/components/ui/sidebar"
export {
  CommunityIcon,
  DashboardIcon,
  ExercisesIcon,
  PlansIcon,
  SessionsIcon,
  SettingsIcon,
} from "@/components/icons"

export type { ChatTransport, ChatRequest, WarmCatalog } from "@/lib/transport"
export type { ChatMessage } from "@/lib/chat"
export type { ChatEvent } from "@/lib/sse"

export {
  MentionText,
  rehypeMentions,
  type MentionFinder,
  type MentionSpan,
} from "@/lib/mentions"

export { createHistoryStore, type HistoryStore } from "@/lib/history"
export type { ChatModelOption } from "@/lib/models"
