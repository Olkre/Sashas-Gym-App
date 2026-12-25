import { useSyncExternalStore } from 'react'
import { navigate } from '../../navigation'

/** A question asked elsewhere in the app, waiting for the chat to send it. */
export type CoachPrompt = { id: string; text: string }
let waiting: CoachPrompt | undefined
const listeners = new Set<() => void>()

function set(next: CoachPrompt | undefined) {
  waiting = next
  listeners.forEach(listener => listener())
}

/** Opens Coach in a new chat and sends the question. */
export function askCoach(text: string) {
  set({ id: crypto.randomUUID(), text })
  void navigate('/chat')
}

export const clearCoachPrompt = () => set(undefined)

export function useCoachPrompt() {
  return useSyncExternalStore(listener => {
    listeners.add(listener)
    return () => { listeners.delete(listener) }
  }, () => waiting)
}
