import type { ReactNode } from 'react'
import { Dialog } from '@base-ui/react/dialog'
import './app-alert.css'

/** UIAlertController's alert: a small centered glass card that zooms in over a dimmed page. */
export function AppAlert({ open, onClose, title, message, children }: { open: boolean; onClose: () => void; title: ReactNode; message?: ReactNode; children: ReactNode }) {
  return <Dialog.Root open={open} onOpenChange={next => { if (!next) onClose() }}>
    <Dialog.Portal>
      <Dialog.Backdrop className="app-alert-backdrop" />
      <Dialog.Popup className="app-alert">
        <Dialog.Title className="app-alert-title">{title}</Dialog.Title>
        {message != null && <Dialog.Description className="app-alert-message" render={<div />}>{message}</Dialog.Description>}
        {children}
      </Dialog.Popup>
    </Dialog.Portal>
  </Dialog.Root>
}
