import type { ReactNode } from 'react'
import { X } from 'lucide-react'
import {
  RoundedDrawer,
  RoundedDrawerBody,
  RoundedDrawerClose,
  RoundedDrawerContent,
  RoundedDrawerDescription,
  RoundedDrawerTitle,
} from 'rounded-drawer'

export function SettingsModal({
  open,
  onClose,
  title,
  description,
  children,
  maxWidth = 'max-w-xl',
  height,
  bodyClassName = 'flex-1 overflow-y-auto py-4 text-left',
}: {
  open: boolean
  onClose: () => void
  title: string
  description?: string
  children: ReactNode
  maxWidth?: string
  /** A fixed sheet height (CSS length) instead of the drawer's half-screen default. */
  height?: string
  bodyClassName?: string
}) {
  return (
    <RoundedDrawer open={open} onOpenChange={(nextOpen) => { if (!nextOpen) onClose() }}>
      <RoundedDrawerContent className={`mx-auto flex w-full ${maxWidth} flex-col text-left`} style={height ? { height } : undefined}>
        <div className="flex items-start justify-between gap-4 border-b border-border/60 pb-3">
          <div className="grid gap-1 text-left">
            <RoundedDrawerTitle className="text-xl font-bold tracking-tight text-foreground">
              {title}
            </RoundedDrawerTitle>
            {description && (
              <RoundedDrawerDescription className="text-sm text-muted-foreground">
                {description}
              </RoundedDrawerDescription>
            )}
          </div>
          <RoundedDrawerClose
            aria-label="Close"
            className="flex size-9 shrink-0 items-center justify-center rounded-full bg-muted text-muted-foreground transition hover:bg-muted/80 hover:text-foreground focus-visible:outline-2 focus-visible:outline-ring"
          >
            <X className="size-4" />
          </RoundedDrawerClose>
        </div>

        <RoundedDrawerBody className={bodyClassName}>
          {children}
        </RoundedDrawerBody>
      </RoundedDrawerContent>
    </RoundedDrawer>
  )
}
