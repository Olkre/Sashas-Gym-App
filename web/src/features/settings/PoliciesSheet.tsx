import { SettingsModal } from './SettingsModal'

const POLICY_SECTIONS = [
  {
    title: '1. Data We Collect',
    body: 'We collect account and app usage data needed to run the app, including email, display name, profile image, and your workout records.',
  },
  {
    title: '2. Analytics',
    body: 'We use PostHog to understand how the app is used and to monitor AI feature performance. Analytics may include your app account identifier, sign-in and feature-use events, and limited event details such as exercise or workout counts, model names, token counts, response timing, and service logs. We do not send workout contents, AI prompts, or AI responses to PostHog. We do not send your email address or display name to PostHog.',
  },
  {
    title: '3. Cloud Storage',
    body: 'Your account details and workout records are stored in cloud infrastructure so your account and workouts sync across sessions and devices.',
  },
  {
    title: '4. Potential Visibility',
    body: 'Some of your data, such as profile details and workout-related information, may potentially be visible to other users where app features allow it.',
  },
  {
    title: '5. Your Deletion Rights',
    body: 'You can delete your account and related training data at any time from profile settings. Deletion is permanent.',
  },
  {
    title: '6. Consent',
    body: 'By creating an account, you confirm that you understand and agree to this data collection, storage, and visibility policy.',
  },
]

export function PoliciesSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Data & Privacy Policy"
      description="Review data collection, storage, and account deletion policies."
      maxWidth="max-w-xl"
    >
      <div className="grid gap-4">
        {POLICY_SECTIONS.map(section => (
          <div key={section.title} className="rounded-2xl border border-border bg-card p-4">
            <h3 className="text-sm font-semibold tracking-tight text-foreground">
              {section.title}
            </h3>
            <p className="mt-1.5 text-xs leading-relaxed text-muted-foreground">
              {section.body}
            </p>
          </div>
        ))}

        <div className="flex justify-end pt-2">
          <button
            type="button"
            onClick={onClose}
            className="rounded-full bg-primary px-5 py-2 text-xs font-semibold text-primary-foreground transition hover:opacity-90"
          >
            Done
          </button>
        </div>
      </div>
    </SettingsModal>
  )
}
