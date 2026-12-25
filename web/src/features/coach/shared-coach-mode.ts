/** An explicit build-time opt-out restores the owner-only Worker for rollback. */
export const sharedCoachEnabled = import.meta.env.VITE_SHARED_COACH !== 'false'
