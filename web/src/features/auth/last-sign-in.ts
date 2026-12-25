/**
 * Which sign-in option this browser used last, kept in localStorage so the welcome
 * screen can point back to it after a sign-out. It holds no account data.
 */

export type SignInMethod = 'apple' | 'google' | 'email'

export const LAST_SIGN_IN_KEY = 'sgym-last-sign-in'

type StorageLike = Pick<Storage, 'getItem' | 'setItem'>

function defaultStorage(): StorageLike | null {
  try {
    return typeof window === 'undefined' ? null : window.localStorage
  } catch {
    return null
  }
}

/** Maps the sign-in names used for analytics (`email`, `signup`, `google`, `apple`) to a button. */
export function signInMethodFor(name: string | null | undefined): SignInMethod | null {
  switch (name) {
    case 'apple':
    case 'google':
      return name
    case 'email':
    case 'signup':
      return 'email'
    default:
      return null
  }
}

export function readLastSignIn(storage: StorageLike | null = defaultStorage()): SignInMethod | null {
  try {
    return signInMethodFor(storage?.getItem(LAST_SIGN_IN_KEY))
  } catch {
    return null
  }
}

export function recordLastSignIn(name: string, storage: StorageLike | null = defaultStorage()): void {
  const method = signInMethodFor(name)
  if (!method) return
  try {
    storage?.setItem(LAST_SIGN_IN_KEY, method)
  } catch {
    // Private browsing or a full quota: the badge is a convenience, not required.
  }
}

export const lastSignInLabel: Record<SignInMethod, string> = {
  apple: 'Last signed in with Apple',
  google: 'Last signed in with Google',
  email: 'Last signed in with email',
}
