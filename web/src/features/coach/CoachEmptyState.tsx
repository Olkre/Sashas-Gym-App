import { AppIcon } from '../../components/icons/AppIcon'
import './coach-empty.css'

/** iOS `CoachSuggestionStrip.prompts`. */
const prompts = [
  'What should I train today?',
  'How am I progressing?',
  'Show my weekly targets',
  'Which muscles need more work?',
  'Give me a recovery plan',
]

/** A new Coach chat, as on iOS: what Coach is for, and prompts to start with. */
export function CoachEmptyState({ send }: { send: (prompt: string) => void }) {
  return <div className="coach-empty">
    <div className="coach-empty-intro">
      <span className="coach-empty-mark" aria-hidden="true"><AppIcon name="sfSparkle" size={22} /></span>
      <h2>SGym</h2>
      <p>Ask about your training, progress, or next workout.</p>
    </div>
    <div className="coach-empty-prompts" role="group" aria-label="Suggested prompts">
      <span>Suggested</span>
      <div>{prompts.map(prompt => <button key={prompt} type="button" className="app-glass-capsule" onClick={() => send(prompt)}>{prompt}</button>)}</div>
    </div>
  </div>
}
