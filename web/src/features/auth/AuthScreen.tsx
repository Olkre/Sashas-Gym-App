import { useState } from 'react'
import { useAuthActions } from '@convex-dev/auth/react'
import { SmoothCorners } from '@lisse/react'
import { Eye, EyeOff, LockKeyhole, Mail, UserRound } from 'lucide-react'
import { markPendingSignIn, resetAnalytics } from '../../analytics'
import { appHref } from '../../app-paths'
import { lastSignInLabel, readLastSignIn, type SignInMethod } from './last-sign-in'

// App icon source: SGym/shared/assets/sgym_logo.jpg
// Copied to web/public/sgym_logo.jpg for Vite serving.
const APP_ICON_SRC = appHref('/sgym_logo.jpg')

// Lisse (https://github.com/JaceThings/Lisse/wiki) smooth corners.
// Per wiki Recipes + Tailwind Integration:
// - <SmoothCorners asChild corners={...}> merges onto the child button
// - drop rounded-* utilities (clip-path handles geometry)
// - shadow-*/border-* are auto-converted to SVG so they follow the squircle.
const PILL_CORNERS = { radius: 26, smoothing: 0.6 } // h-52 pill -> radius = height / 2
const GUEST_PILL_CORNERS = { radius: 28, smoothing: 0.6 } // h-56 pill
const SUBMIT_PILL_CORNERS = { radius: 24, smoothing: 0.6 } // h-48 pill
const PANEL_CORNERS = { radius: 24, smoothing: 0.7 } // Dialog recipe
const FIELD_CORNERS = { radius: 14, smoothing: 0.6 }
const ICON_CORNERS = { radius: 30, smoothing: 0.8 }

function AppleIcon({ className = 'size-5' }: { className?: string }) {
  return (
    <svg viewBox="0 0 384 512" className={className} fill="currentColor" aria-hidden="true">
      <path d="M318.7 268.7c-.2-36.7 16.4-64.4 50-84.8-18.8-26.9-47.2-41.7-84.7-44.6-35.5-2.8-74.3 20.7-88.5 20.7-15 0-49.4-19.7-76.4-19.7C63.3 141.2 4 184.8 4 273.5q0 39.3 14.4 81.2c12.8 36.7 59 126.7 107.2 125.2 25.2-.6 43-17.9 75.8-17.9 31.8 0 48.3 17.9 76.4 17.9 48.6-.7 90.4-82.5 102.6-119.3-65.2-30.7-61.7-90-61.7-91.9zm-56.6-164.2c27.3-32.4 24.8-61.9 24-72.5-24.1 1.4-52 16.4-67.9 34.9-17.5 19.8-27.8 44.3-25.6 71.9 26.1 2 49.9-11.4 69.5-34.3z" />
    </svg>
  )
}

function GoogleIcon({ className = 'size-5' }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden="true">
      <path
        d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92a5.06 5.06 0 0 1-2.2 3.32v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.1z"
        fill="#4285F4"
      />
      <path
        d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"
        fill="#34A853"
      />
      <path
        d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z"
        fill="#FBBC05"
      />
      <path
        d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"
        fill="#EA4335"
      />
    </svg>
  )
}

// No rounded-* here: Lisse clip-path provides the pill geometry.
const pillBase =
  'relative flex h-[52px] w-full items-center justify-center gap-2 text-[17px] font-semibold transition active:scale-[0.99] disabled:cursor-wait disabled:opacity-60'

/** Marks the option this browser signed in with last. The text is the label for assistive tech. */
function LastUsedBadge({ method, onDark }: { method: SignInMethod; onDark: boolean }) {
  return (
    <span
      title={lastSignInLabel[method]}
      className={`pointer-events-none absolute top-1/2 right-4 -translate-y-1/2 rounded-full px-2 py-0.5 text-[11px] leading-4 font-medium ${
        onDark ? 'bg-white/20 text-white/90' : 'bg-black/[0.06] text-neutral-500'
      }`}
    >
      <span aria-hidden="true">Last used</span>
      <span className="sr-only">{lastSignInLabel[method]}</span>
    </span>
  )
}

function normalizeAuthError(error: unknown, fallback: string): string {
  if (error instanceof Error) {
    const message = error.message.trim()
    if (message.includes('InvalidAccountId')) {
      return 'Account not found'
    }
    if (message.includes('InvalidSecret')) {
      return 'Wrong password. Please try again.'
    }
    if (
      message.includes('[CONVEX') ||
      message.includes('Request ID') ||
      message.includes('Server Error')
    ) {
      return 'Something went wrong on our side. Please try again.'
    }
    return message.split('\n')[0].trim() || fallback
  }
  return fallback
}

export function AuthScreen({ onContinueAsGuest }: { onContinueAsGuest: () => void }) {
  const { signIn } = useAuthActions()
  const [emailForm, setEmailForm] = useState<'signIn' | 'signUp' | null>(null)
  const [name, setName] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [showPassword, setShowPassword] = useState(false)
  const [error, setError] = useState(() => {
    const params = new URLSearchParams(window.location.search)
    const oauthError = params.get('error_description') ?? params.get('error')
    if (!oauthError) return ''
    const decoded = oauthError.replaceAll('+', ' ')
    if (decoded.includes('InvalidAccountId')) {
      return 'Account not found'
    }
    return decoded
  })
  const [isSubmitting, setIsSubmitting] = useState(false)
  const [oauthProvider, setOauthProvider] = useState<'google' | 'apple' | null>(null)
  const busy = isSubmitting || oauthProvider !== null
  const [lastMethod] = useState(() => readLastSignIn())

  async function handleSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!emailForm) return
    setError('')
    setIsSubmitting(true)
    markPendingSignIn(emailForm === 'signUp' ? 'signup' : 'email')
    try {
      await signIn('password', {
        flow: emailForm,
        email: email.trim().toLowerCase(),
        password,
        ...(emailForm === 'signUp' ? { name: name.trim() } : {}),
      })
    } catch (authError) {
      resetAnalytics()
      setError(
        normalizeAuthError(authError, 'Unable to authenticate. Please try again.'),
      )
    } finally {
      setIsSubmitting(false)
    }
  }

  async function handleOAuth(provider: 'google' | 'apple') {
    setError('')
    setOauthProvider(provider)
    markPendingSignIn(provider)
    try {
      await signIn(provider, { redirectTo: window.location.origin + appHref(window.location.pathname) })
    } catch (authError) {
      resetAnalytics()
      setError(
        normalizeAuthError(
          authError,
          `Unable to continue with ${provider}. Please try again.`,
        ),
      )
      setOauthProvider(null)
    }
  }

  function toggleEmailForm(next: 'signIn' | 'signUp') {
    setError('')
    setEmailForm((current) => (current === next ? null : next))
  }

  return (
    // The embedded chat locks document scroll app-wide, so this screen scrolls itself;
    // my-auto centers it when it fits and lets it scroll from the top when it doesn't.
    <div className="flex h-dvh flex-col items-center overflow-y-auto overscroll-contain bg-[#efefef] px-6 pt-[max(24px,env(safe-area-inset-top))] pb-[max(24px,env(safe-area-inset-bottom))] text-black">
      <div className="my-auto flex w-full max-w-[380px] flex-col">
        {/* App icon — from shared/assets/sgym_logo.jpg, Lisse squircle */}
        <SmoothCorners
          corners={ICON_CORNERS}
          className="size-28 shadow-[0_8px_24px_rgba(0,0,0,0.12)]"
        >
          <img src={APP_ICON_SRC} alt="Sasha's Gym app icon" className="size-full object-cover" />
        </SmoothCorners>

        <h1 className="mt-6 text-[34px] leading-[1.05] font-extrabold tracking-[-0.02em] text-black">
          Welcome to
          <br />
          Sasha&rsquo;s Gym App!
        </h1>
        <p className="mt-2 text-[17px] text-[#6e6e6e]">Track your workout data here</p>

        <div className="mt-6 flex flex-col gap-3">
          <SmoothCorners asChild corners={PILL_CORNERS}>
            <button
              type="button"
              disabled={busy}
              onClick={() => void handleOAuth('apple')}
              className={`${pillBase} bg-black text-white hover:bg-black/90`}
            >
              <AppleIcon aria-hidden="true" />
              {oauthProvider === 'apple' ? 'Connecting…' : 'Continue with Apple'}
              {lastMethod === 'apple' ? <LastUsedBadge method="apple" onDark /> : null}
            </button>
          </SmoothCorners>

          <SmoothCorners asChild corners={PILL_CORNERS}>
            <button
              type="button"
              disabled={busy}
              onClick={() => void handleOAuth('google')}
              className={`${pillBase} bg-[#120a6b] text-white hover:bg-[#120a6b]/90`}
            >
              <GoogleIcon />
              {oauthProvider === 'google' ? 'Connecting…' : 'Continue with Google'}
              {lastMethod === 'google' ? <LastUsedBadge method="google" onDark /> : null}
            </button>
          </SmoothCorners>

          <SmoothCorners asChild corners={PILL_CORNERS}>
            <button
              type="button"
              disabled={busy}
              onClick={() => toggleEmailForm('signUp')}
              aria-expanded={emailForm === 'signUp'}
              className={`${pillBase} border border-black/[0.06] bg-white text-black shadow-[0_2px_12px_rgba(0,0,0,0.06)] hover:bg-neutral-50`}
            >
              Create via Email
            </button>
          </SmoothCorners>

          {/* Email sign-in expands when selected */}
          {emailForm === 'signUp' && (
            <SmoothCorners
              asChild
              corners={PANEL_CORNERS}
              className="border border-black/[0.06] bg-white p-4 shadow-[0_2px_12px_rgba(0,0,0,0.06)]"
            >
              <form onSubmit={handleSubmit}>
                <div className="flex flex-col gap-3">
                  <label className="grid gap-1.5 text-left text-[13px] font-semibold text-neutral-600">
                    Name
                    <SmoothCorners asChild corners={FIELD_CORNERS}>
                      <span className="flex h-12 items-center gap-2 bg-neutral-100 px-3 font-normal">
                        <UserRound className="size-4 text-neutral-500" aria-hidden="true" />
                        <input
                          value={name}
                          onChange={(e) => setName(e.target.value)}
                          placeholder="Sasha K."
                          autoComplete="name"
                          required
                          className="w-full bg-transparent text-[16px] text-black outline-none placeholder:text-neutral-400"
                        />
                      </span>
                    </SmoothCorners>
                  </label>
                  <label className="grid gap-1.5 text-left text-[13px] font-semibold text-neutral-600">
                    Email
                    <SmoothCorners asChild corners={FIELD_CORNERS}>
                      <span className="flex h-12 items-center gap-2 bg-neutral-100 px-3 font-normal">
                        <Mail className="size-4 text-neutral-500" aria-hidden="true" />
                        <input
                          type="email"
                          value={email}
                          onChange={(e) => setEmail(e.target.value)}
                          placeholder="you@example.com"
                          autoComplete="email"
                          spellCheck={false}
                          required
                          className="w-full bg-transparent text-[16px] text-black outline-none placeholder:text-neutral-400"
                        />
                      </span>
                    </SmoothCorners>
                  </label>
                  <label className="grid gap-1.5 text-left text-[13px] font-semibold text-neutral-600">
                    Password
                    <SmoothCorners asChild corners={FIELD_CORNERS}>
                      <span className="flex h-12 items-center gap-2 bg-neutral-100 px-3 font-normal">
                        <LockKeyhole className="size-4 text-neutral-500" aria-hidden="true" />
                        <input
                          type={showPassword ? 'text' : 'password'}
                          value={password}
                          onChange={(e) => setPassword(e.target.value)}
                          placeholder="Choose a password"
                          autoComplete="new-password"
                          minLength={1}
                          required
                          className="w-full bg-transparent text-[16px] text-black outline-none placeholder:text-neutral-400"
                        />
                        <button
                          type="button"
                          aria-label={showPassword ? 'Hide password' : 'Show password'}
                          onClick={() => setShowPassword((v) => !v)}
                          className="text-neutral-500"
                        >
                          {showPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
                        </button>
                      </span>
                    </SmoothCorners>
                  </label>
                  {error ? <p className="text-[13px] text-red-600">{error}</p> : null}
                  <SmoothCorners asChild corners={SUBMIT_PILL_CORNERS}>
                    <button
                      type="submit"
                      disabled={busy}
                      className="flex h-[48px] w-full items-center justify-center bg-black text-[16px] font-semibold text-white transition hover:bg-black/90 active:scale-[0.99] disabled:cursor-wait disabled:opacity-60"
                    >
                      {isSubmitting ? 'Please wait…' : 'Create account'}
                    </button>
                  </SmoothCorners>
                  <p className="text-center text-[14px] text-neutral-500">
                    Already have an account?{' '}
                    <button
                      type="button"
                      className="font-semibold text-black underline-offset-2 hover:underline"
                      onClick={() => toggleEmailForm('signIn')}
                    >
                      Log in
                    </button>
                  </p>
                </div>
              </form>
            </SmoothCorners>
          )}

          <p className="py-0.5 text-center text-[15px] text-[#8e8e8e]">or</p>

          <SmoothCorners asChild corners={PILL_CORNERS}>
            <button
              type="button"
              disabled={busy}
              onClick={() => toggleEmailForm('signIn')}
              aria-expanded={emailForm === 'signIn'}
              className={`${pillBase} border border-black/[0.06] bg-white text-black shadow-[0_2px_12px_rgba(0,0,0,0.06)] hover:bg-neutral-50`}
            >
              Log in to existing account
              {lastMethod === 'email' ? <LastUsedBadge method="email" onDark={false} /> : null}
            </button>
          </SmoothCorners>

          {emailForm === 'signIn' && (
            <SmoothCorners
              asChild
              corners={PANEL_CORNERS}
              className="border border-black/[0.06] bg-white p-4 shadow-[0_2px_12px_rgba(0,0,0,0.06)]"
            >
              <form onSubmit={handleSubmit}>
                <div className="flex flex-col gap-3">
                  <label className="grid gap-1.5 text-left text-[13px] font-semibold text-neutral-600">
                    Email
                    <SmoothCorners asChild corners={FIELD_CORNERS}>
                      <span className="flex h-12 items-center gap-2 bg-neutral-100 px-3 font-normal">
                        <Mail className="size-4 text-neutral-500" aria-hidden="true" />
                        <input
                          type="email"
                          value={email}
                          onChange={(e) => setEmail(e.target.value)}
                          placeholder="you@example.com"
                          name="username"
                          autoComplete="username"
                          spellCheck={false}
                          required
                          className="w-full bg-transparent text-[16px] text-black outline-none placeholder:text-neutral-400"
                        />
                      </span>
                    </SmoothCorners>
                  </label>
                  <label className="grid gap-1.5 text-left text-[13px] font-semibold text-neutral-600">
                    Password
                    <SmoothCorners asChild corners={FIELD_CORNERS}>
                      <span className="flex h-12 items-center gap-2 bg-neutral-100 px-3 font-normal">
                        <LockKeyhole className="size-4 text-neutral-500" aria-hidden="true" />
                        <input
                          type={showPassword ? 'text' : 'password'}
                          value={password}
                          onChange={(e) => setPassword(e.target.value)}
                          placeholder="Your password"
                          name="password"
                          autoComplete="current-password"
                          minLength={1}
                          required
                          className="w-full bg-transparent text-[16px] text-black outline-none placeholder:text-neutral-400"
                        />
                        <button
                          type="button"
                          aria-label={showPassword ? 'Hide password' : 'Show password'}
                          onClick={() => setShowPassword((v) => !v)}
                          className="text-neutral-500"
                        >
                          {showPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
                        </button>
                      </span>
                    </SmoothCorners>
                  </label>
                  {error ? <p className="text-[13px] text-red-600">{error}</p> : null}
                  <SmoothCorners asChild corners={SUBMIT_PILL_CORNERS}>
                    <button
                      type="submit"
                      disabled={busy}
                      className="flex h-[48px] w-full items-center justify-center bg-black text-[16px] font-semibold text-white transition hover:bg-black/90 active:scale-[0.99] disabled:cursor-wait disabled:opacity-60"
                    >
                      {isSubmitting ? 'Please wait…' : 'Log in'}
                    </button>
                  </SmoothCorners>
                  <p className="text-center text-[14px] text-neutral-500">
                    New to SGym?{' '}
                    <button
                      type="button"
                      className="font-semibold text-black underline-offset-2 hover:underline"
                      onClick={() => toggleEmailForm('signUp')}
                    >
                      Create an account
                    </button>
                  </p>
                </div>
              </form>
            </SmoothCorners>
          )}

          {/* OAuth-only errors (when email form is closed) */}
          {!emailForm && error ? (
            <p className="text-center text-[13px] text-red-600">{error}</p>
          ) : null}

          <div className="mt-1 flex flex-col gap-2 border-t border-black/10 pt-4">
            <SmoothCorners asChild corners={GUEST_PILL_CORNERS}>
              <button
                type="button"
                disabled={busy}
                onClick={onContinueAsGuest}
                className="flex h-[56px] w-full items-center justify-center gap-2 bg-[#2e2e30] text-[17px] font-semibold text-white transition hover:bg-[#2e2e30]/90 active:scale-[0.99] disabled:cursor-wait disabled:opacity-60"
              >
                <UserRound className="size-5" aria-hidden="true" />
                Continue as Guest
              </button>
            </SmoothCorners>
          </div>
        </div>
      </div>
    </div>
  )
}

export function MissingConvexConfig() {
  return (
    <div className="flex min-h-dvh items-center justify-center bg-[#efefef] p-6 text-black">
      <div className="w-full max-w-[380px]">
        <SmoothCorners
          corners={ICON_CORNERS}
          className="size-28 shadow-[0_8px_24px_rgba(0,0,0,0.12)]"
        >
          <img src={APP_ICON_SRC} alt="Sasha's Gym app icon" className="size-full object-cover" />
        </SmoothCorners>
        <h1 className="mt-6 text-[28px] font-extrabold tracking-tight">
          Connect your training data.
        </h1>
        <p className="mt-2 text-[16px] text-[#6e6e6e]">
          Add <code className="font-mono text-black">VITE_CONVEX_URL</code> to{' '}
          <code className="font-mono text-black">web/.env.local</code>, then restart the Vite
          server.
        </p>
      </div>
    </div>
  )
}
