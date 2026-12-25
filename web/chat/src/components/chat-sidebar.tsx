import { useCallback, useEffect, useRef, useState, type ReactNode } from "react"
import {
  ChevronDownIcon,
  MoonColorIcon,
  PanelLeftCloseIcon,
  PanelLeftOpenIcon,
  SearchIcon,
  ChatPlusIcon,
  SunColorIcon,
  Trash2Icon,
  XIcon,
} from "@/components/icons"

import "./chat-sidebar.css"
import { GlideMenu } from "@/components/glide-menu"
import { useTheme } from "@/components/theme-provider"
import { Sidebar, SidebarRail, useSidebar } from "@/components/ui/sidebar"
import { groupByDate, type Conversation } from "@/lib/history"
import { cn } from "@/lib/utils"
import appIcon from "../../../../shared/assets/favicon_256px.png"

/*
 * Compact chat sidebar. Rows share one gliding hover highlight. Collapsing
 * narrows the panel to an icon rail: the content column keeps its full
 * width inside, so icons stay put while labels fade out.
 */

const glideHighlight = "rounded-[7px] bg-sidebar-accent"
const row =
  "sidebar-row relative z-10 mx-2 flex h-8 items-center rounded-lg px-2 text-left text-sm font-medium transition-[width,background-color,color,scale] duration-150 outline-none active:scale-[0.98]"
const activeRow =
  "bg-sidebar-accent text-sidebar-accent-foreground group-data-[gliding=true]/glide:bg-transparent"
const iconButton =
  "flex size-8 shrink-0 items-center justify-center rounded-lg text-muted-foreground transition-[opacity,background-color,color,scale] duration-150 outline-none hover:bg-sidebar-accent hover:text-sidebar-accent-foreground focus-visible:ring-2 focus-visible:ring-sidebar-ring active:scale-[0.96] [&_svg]:size-4"

function useSidebarPress() {
  const [pressing, setPressing] = useState(false)
  const pressStarted = useRef(0)
  const releaseTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => () => {
    if (releaseTimer.current !== null) clearTimeout(releaseTimer.current)
  }, [])

  function releasePress() {
    if (releaseTimer.current !== null) clearTimeout(releaseTimer.current)
    // Quick taps still reach the pressed pose before the spring release.
    const remaining = Math.max(0, 100 - (performance.now() - pressStarted.current))
    releaseTimer.current = setTimeout(() => {
      setPressing(false)
      releaseTimer.current = null
    }, remaining)
  }

  return {
    "data-pressing": pressing ? "true" as const : undefined,
    onPointerDown(event: { button: number }) {
      if (event.button !== 0) return
      if (releaseTimer.current !== null) clearTimeout(releaseTimer.current)
      pressStarted.current = performance.now()
      setPressing(true)
    },
    onPointerUp: releasePress,
    onPointerLeave: releasePress,
    onPointerCancel: releasePress,
  }
}

function RailButton({
  icon,
  pressedIcon,
  active = false,
  label,
  onClick,
  collapsed,
}: {
  icon: ReactNode
  pressedIcon?: ReactNode
  active?: boolean
  label: string
  onClick: () => void
  collapsed: boolean
}) {
  const press = useSidebarPress()
  return (
    <button
      {...press}
      data-row
      type="button"
      aria-current={active ? "page" : undefined}
      onClick={onClick}
      title={collapsed ? label : undefined}
      className={cn(
        row,
        "sidebar-nav-row text-sidebar-foreground/80 hover:text-sidebar-foreground",
        active && activeRow
      )}
    >
      <span aria-hidden="true" className={cn("sidebar-nav-icon sidebar-rail-icon grid size-5 shrink-0 place-items-center [&_svg]:size-[18px]", pressedIcon && "sidebar-nav-icon--paired")}>
        <span className="sidebar-nav-icon-solid">{icon}</span>
        {pressedIcon && <span className="sidebar-nav-icon-color">{pressedIcon}</span>}
      </span>
      <span className="sidebar-copy sidebar-nav-label ml-1.5 min-w-0 flex-1 truncate">
        {label}
      </span>
    </button>
  )
}

/** A sidebar link row for host apps (dashboard, sessions, ...). */
export function SidebarNavLink({
  href,
  icon,
  activeIcon,
  label,
  active = false,
}: {
  href: string
  icon: ReactNode
  /** Shown instead of `icon` on the current page, e.g. a colored version. */
  activeIcon?: ReactNode
  label: string
  active?: boolean
}) {
  const { isMobile, setOpenMobile, state } = useSidebar()
  const collapsed = !isMobile && state === "collapsed"
  const press = useSidebarPress()

  return (
    <a
      data-row
      {...press}
      href={href}
      title={collapsed ? label : undefined}
      aria-current={active ? "page" : undefined}
      onClick={() => {
        if (isMobile) setOpenMobile(false)
      }}
      className={cn(
        row,
        "sidebar-nav-row",
        active
          ? activeRow
          : "text-sidebar-foreground/65 hover:text-sidebar-foreground"
      )}
    >
      <span
        aria-hidden="true"
        className={cn("sidebar-nav-icon grid size-5 shrink-0 place-items-center [&_svg]:size-[18px]", activeIcon && "sidebar-nav-icon--paired")}
      >
        <span className="sidebar-nav-icon-solid">{icon}</span>
        {activeIcon && (
          <span className="sidebar-nav-icon-color">{activeIcon}</span>
        )}
      </span>
      <span className="sidebar-copy sidebar-nav-label ml-1.5 min-w-0 flex-1 truncate">
        {label}
      </span>
    </a>
  )
}

function ThemeToggle({ collapsed }: { collapsed: boolean }) {
  const { theme, setTheme } = useTheme()
  const dark =
    theme === "dark" ||
    (theme === "system" &&
      window.matchMedia("(prefers-color-scheme: dark)").matches)

  return (
    <RailButton
      icon={dark ? <SunColorIcon /> : <MoonColorIcon />}
      label={dark ? "Light mode" : "Dark mode"}
      collapsed={collapsed}
      onClick={() => setTheme(dark ? "light" : "dark")}
    />
  )
}

export function ChatSidebar({
  conversations,
  activeId,
  runningIds,
  onSelect,
  onNew,
  onDelete,
  nav,
  footerNav,
  brand = "SGym Coach",
}: {
  nav?: ReactNode
  footerNav?: ReactNode
  brand?: string
  conversations: Conversation[]
  activeId: string
  runningIds: ReadonlySet<string>
  onSelect: (id: string) => void
  onNew: () => void
  onDelete: (id: string) => void
}) {
  const { isMobile, setOpenMobile, state, toggleSidebar } = useSidebar()
  const collapsed = !isMobile && state === "collapsed"
  const [searchOpen, setSearchOpen] = useState(false)
  const [query, setQuery] = useState("")
  const [chatsOpen, setChatsOpen] = useState(true)
  const listOpen = chatsOpen || searchOpen
  const searchRef = useRef<HTMLInputElement>(null)
  const chatsScrollRef = useRef<HTMLDivElement>(null)
  const [scrollFade, setScrollFade] = useState({ top: false, bottom: false })

  const updateScrollFade = useCallback(() => {
    const el = chatsScrollRef.current
    if (!el) return
    const top = el.scrollTop > 2
    const bottom = el.scrollTop + el.clientHeight < el.scrollHeight - 2
    setScrollFade((prev) => (prev.top === top && prev.bottom === bottom ? prev : { top, bottom }))
  }, [])

  useEffect(() => {
    updateScrollFade()
    const el = chatsScrollRef.current
    if (!el || typeof ResizeObserver === "undefined") return
    const observer = new ResizeObserver(() => updateScrollFade())
    observer.observe(el)
    if (el.firstElementChild) observer.observe(el.firstElementChild)
    return () => observer.disconnect()
  }, [updateScrollFade, listOpen, conversations.length, query])

  // Collapsing (button, rail or ⌘B) closes and clears the search.
  const [wasCollapsed, setWasCollapsed] = useState(collapsed)
  if (collapsed !== wasCollapsed) {
    setWasCollapsed(collapsed)
    if (collapsed) {
      setSearchOpen(false)
      setQuery("")
    }
  }

  useEffect(() => {
    if (searchOpen) searchRef.current?.focus()
  }, [searchOpen])

  const q = query.trim().toLowerCase()
  const groups = groupByDate(
    q
      ? conversations.filter((c) => c.title.toLowerCase().includes(q))
      : conversations
  )

  function closeSearch() {
    setSearchOpen(false)
    setQuery("")
  }

  // On phones the sidebar is a sheet; close it after picking something.
  function done() {
    if (isMobile) setOpenMobile(false)
  }

  return (
    <Sidebar collapsible="icon" className="chat-sidebar">
      <div className="chat-sidebar-safe flex min-h-0 w-(--sidebar-width) flex-1 flex-col">
        {/* Keep the toggle anchored to the same left edge in either width. */}
        <div className="relative mb-2.5 h-20 shrink-0">
          <div
            aria-hidden={collapsed}
            className="sidebar-brand absolute top-11 right-2 left-1.5 flex h-8 items-center gap-2 px-1"
          >
            <img src={appIcon} alt="" className="size-8 shrink-0 rounded-lg object-contain" />
            <span className="truncate text-sm font-semibold">{brand}</span>
          </div>
          <button
            type="button"
            aria-label={
              isMobile
                ? "Close sidebar"
                : collapsed
                  ? "Expand sidebar"
                  : "Collapse sidebar"
            }
            aria-expanded={!collapsed}
            title={
              isMobile
                ? "Close sidebar"
                : collapsed
                  ? "Expand sidebar (⌘B)"
                  : "Collapse sidebar (⌘B)"
            }
            onClick={toggleSidebar}
            className={cn(iconButton, "absolute top-1 left-2.5")}
          >
            {collapsed ? <PanelLeftOpenIcon /> : <PanelLeftCloseIcon />}
          </button>
        </div>

        <GlideMenu
          highlightClassName={cn(glideHighlight, "sidebar-selection-highlight")}
          className="flex flex-col gap-px"
          selectionSelector={nav ? '[aria-current="page"]' : undefined}
        >
          <div data-ai-only className={nav ? "mb-2" : undefined}>
            <RailButton
              icon={<ChatPlusIcon />}
              pressedIcon={<ChatPlusIcon colored />}
              active={Boolean(activeId)}
              label="New chat"
              collapsed={collapsed}
              onClick={() => {
                onNew()
                done()
              }}
            />
          </div>
          {nav}
        </GlideMenu>

        <div
          inert={collapsed}
          data-ai-only
          className="sidebar-copy mt-3 flex min-h-0 flex-1 flex-col"
        >
          {/* "Chats" header; the search field grows right to left over it. */}
          <div className="relative mx-2 mt-1 mb-1 h-8 shrink-0">
            <button
              type="button"
              aria-hidden={searchOpen}
              tabIndex={searchOpen ? -1 : 0}
              aria-expanded={chatsOpen}
              aria-controls="chat-history-list"
              aria-label={chatsOpen ? "Collapse chats" : "Expand chats"}
              onClick={() => setChatsOpen((open) => !open)}
              className={cn(
                "sidebar-search-motion absolute inset-y-0 left-0 flex items-center gap-1.5 rounded-lg px-2 text-[12.5px] font-medium text-muted-foreground transition-[opacity,translate,color] outline-none hover:text-sidebar-foreground focus-visible:ring-2 focus-visible:ring-sidebar-ring",
                searchOpen && "pointer-events-none -translate-x-1 opacity-0"
              )}
            >
              <ChevronDownIcon
                className={cn(
                  "size-4 transition-transform duration-200 ease-out",
                  !chatsOpen && "-rotate-90"
                )}
              />
              <span>Chats</span>
            </button>

            <button
              type="button"
              aria-label="Search chats"
              aria-expanded={searchOpen}
              tabIndex={searchOpen ? -1 : 0}
              onClick={() => setSearchOpen(true)}
              className={cn(
                iconButton,
                "sidebar-search-motion absolute top-0 right-0 z-10",
                searchOpen && "pointer-events-none opacity-0"
              )}
            >
              <SearchIcon />
            </button>

            <div
              className={cn(
                "sidebar-search-motion absolute top-0 right-0 z-20 flex h-8 items-center overflow-hidden rounded-lg bg-background text-muted-foreground shadow-xs ring-1 ring-sidebar-border transition-[width,opacity] focus-within:text-sidebar-foreground",
                searchOpen
                  ? "w-full opacity-100"
                  : "pointer-events-none w-7 opacity-0"
              )}
            >
              <SearchIcon className="ml-2 size-[15px] shrink-0" />
              <input
                ref={searchRef}
                value={query}
                tabIndex={searchOpen ? 0 : -1}
                onChange={(e) => setQuery(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Escape") closeSearch()
                }}
                placeholder="Search chats"
                aria-label="Search chat history"
                className="ml-1.5 min-w-0 flex-1 bg-transparent text-[13px] font-medium text-sidebar-foreground outline-none placeholder:text-muted-foreground"
              />
              <button
                type="button"
                aria-label="Close chat search"
                tabIndex={searchOpen ? 0 : -1}
                onClick={closeSearch}
                className={iconButton}
              >
                <XIcon />
              </button>
            </div>
          </div>

          <div
            ref={chatsScrollRef}
            onScroll={updateScrollFade}
            style={
              scrollFade.top || scrollFade.bottom
                ? {
                    maskImage: `linear-gradient(to bottom, ${scrollFade.top ? "transparent 0, black 22px" : "black 0"}, ${scrollFade.bottom ? "black calc(100% - 22px), transparent 100%" : "black 100%"})`,
                    WebkitMaskImage: `linear-gradient(to bottom, ${scrollFade.top ? "transparent 0, black 22px" : "black 0"}, ${scrollFade.bottom ? "black calc(100% - 22px), transparent 100%" : "black 100%"})`,
                  }
                : undefined
            }
            className="no-scrollbar min-h-0 overflow-y-auto pb-2"
          >
            {/* Collapsible list; an open search always shows its results. */}
            <div
              id="chat-history-list"
              inert={!listOpen}
              className={cn(
                "grid transition-[grid-template-rows,opacity] duration-200 ease-out motion-reduce:transition-none",
                listOpen
                  ? "grid-rows-[1fr] opacity-100"
                  : "grid-rows-[0fr] opacity-0"
              )}
            >
              <div className="min-h-0 overflow-hidden">
                {conversations.length === 0 ? (
                  <p className="mx-2 px-2 py-1 text-[12.5px] text-muted-foreground">
                    Your chats will show up here.
                  </p>
                ) : groups.length === 0 ? (
                  <p className="mx-2 px-2 py-1 text-[12.5px] text-muted-foreground">
                    No chats found
                  </p>
                ) : (
                  <GlideMenu
                    highlightClassName={glideHighlight}
                    className="flex flex-col gap-px"
                  >
                    {groups.map((group, i) => (
                      <div
                        key={group.label}
                        role="group"
                        aria-label={group.label}
                        className="flex flex-col gap-px"
                      >
                        <div
                          className={cn(
                            "mx-2 px-2 pb-1 text-[11.5px] font-medium text-muted-foreground/80",
                            i === 0 ? "pt-0.5" : "pt-3"
                          )}
                        >
                          {group.label}
                        </div>
                        {group.items.map((c) => {
                          const active = c.id === activeId
                          const running = runningIds.has(c.id)
                          return (
                            <div
                              key={c.id}
                              data-row
                              className={cn(
                                row,
                                "group/row p-0",
                                active
                                  ? activeRow
                                  : "text-sidebar-foreground/75 hover:text-sidebar-foreground"
                              )}
                            >
                              <button
                                type="button"
                                title={running ? `${c.title} · Reply in progress` : c.title}
                                aria-label={running ? `${c.title}, reply in progress` : undefined}
                                aria-current={active ? "page" : undefined}
                                onClick={() => {
                                  onSelect(c.id)
                                  done()
                                }}
                                className="flex h-full min-w-0 flex-1 items-center gap-1.5 rounded-lg pr-9 pl-2 text-left outline-none focus-visible:ring-2 focus-visible:ring-sidebar-ring md:pr-2 md:group-focus-within/row:pr-9 md:group-hover/row:pr-9"
                              >
                                <span className="min-w-0 flex-1 truncate">{c.title}</span>
                                {running && (
                                  <span
                                    aria-hidden="true"
                                    className="size-1.5 shrink-0 rounded-full bg-primary"
                                  />
                                )}
                              </button>
                              <button
                                type="button"
                                aria-label={`Delete "${c.title}"`}
                                onClick={() => onDelete(c.id)}
                                className={cn(
                                  iconButton,
                                  "absolute top-0.5 right-0.5 size-7 hover:bg-background/70 md:opacity-0 md:group-hover/row:opacity-100 md:focus-visible:opacity-100 [&_svg]:size-3.5"
                                )}
                              >
                                <Trash2Icon />
                              </button>
                            </div>
                          )
                        })}
                      </div>
                    ))}
                  </GlideMenu>
                )}
              </div>
            </div>
          </div>
        </div>

        {/* Footer */}
        <GlideMenu
          highlightClassName={cn(glideHighlight, "sidebar-selection-highlight")}
          className="mt-2 flex shrink-0 flex-col gap-px"
          selectionSelector={footerNav ? '[aria-current="page"]' : undefined}
        >
          {footerNav}
          <ThemeToggle collapsed={collapsed} />
        </GlideMenu>
      </div>
      <SidebarRail />
    </Sidebar>
  )
}
