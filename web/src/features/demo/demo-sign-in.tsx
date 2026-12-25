// The demo's one sign-in prompt. It opens when a visitor reaches something the
// sample account cannot do (uploads, other people, Coach past its allowance).
import { useEffect, useState } from 'react'
import { SettingsModal } from '../settings/SettingsModal'
import { DEMO_SIGN_IN_EVENT, leaveDemo } from './demo'

export function DemoSignInSheet() {
  const [reason, setReason] = useState<string | null>(null)
  useEffect(() => {
    const open = (event: Event) => setReason((event as CustomEvent<string>).detail || 'Sign in to keep going.')
    window.addEventListener(DEMO_SIGN_IN_EVENT, open)
    return () => window.removeEventListener(DEMO_SIGN_IN_EVENT, open)
  }, [])
  return <SettingsModal open={reason !== null} onClose={() => setReason(null)} title="Make it yours" maxWidth="max-w-md">
    <div className="demo-sign-in-sheet grid gap-4">
      <p className="text-sm text-muted-foreground">{reason} This is a sample account: everything you change here stays in this tab and is gone when you leave.</p>
      <div className="flex flex-wrap gap-2">
        <a href="/app/?signin" target="_top" className="detail-button" onClick={leaveDemo}>Sign in or create an account</a>
        <button type="button" className="detail-button is-secondary" onClick={() => setReason(null)}>Keep exploring</button>
      </div>
    </div>
  </SettingsModal>
}
