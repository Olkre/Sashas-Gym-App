# Fast Gym onboarding ideas

Fast Gym is built around one job: get into a workout quickly, log sets with little friction, and trust that the workout is saved. Onboarding should make that first successful workout feel easy without putting a tour in front of the Start button.

## Recommended direction: progressive onboarding

Keep account entry familiar, then teach features in context as the person reaches them. The first-run path should be short, skippable, and useful for both new accounts and the guest account.

### 1. Make the welcome screen explain the payoff

Replace the generic “Track your workout data here” subtitle with a concrete promise, for example: “Start a workout in seconds. Log sets as you go. Pick up where you left off.” Keep Apple, Google, email, and guest options visible. A small secondary line can say that guest mode is a quick way to try the app, with account choices available later.

### 2. Give first-time users one clear next step

On Home, show a compact first-run card above the usual content:

- **Ready for your first workout?** Start a session and add exercises as you go.
- Primary action: **Start workout**.
- Secondary action: **See how it works** (a short, dismissible three-step preview).

Do not ask for goals, body details, notification access, or Health access before this action. Request optional permissions only when the related feature is used.

### 3. Teach the core loop during the first workout

Use brief contextual hints that disappear after use: “Add an exercise”, “Tap a set to log it”, and “Your changes save as you go.” Show at most one hint at a time, with a dismiss control. Avoid blocking coach marks or a forced sample workout. If the person already knows the flow, they can simply start logging.

### 4. Make the first completion feel rewarding

After the first workout is saved, show a concise success state: workout complete, exercises/sets recorded, and a link to the saved workout. Offer one optional next step, such as enabling Health export or asking Coach for a next-workout idea. Don’t bundle several asks into the completion moment.

### 5. Bring secondary features in when they become relevant

- **Coach:** On the Coach tab, offer a few example questions (“What should I train next?”, “How is my bench progressing?”) rather than explaining Coach during sign-in.
- **Saved plans:** Explain importing a plan when the user opens the plan library or starts a workout with no exercises.
- **Live Activities:** Introduce the option after a workout starts, when the timer and break countdown have context.
- **Apple Health:** Ask when a completed workout can first be exported, with a clear opt-in and explanation.
- **Profile and preferences:** Keep these discoverable in Profile; avoid front-loading customization.

## Alternative concepts to explore

### “Start now” onboarding

Go straight from sign-in to Home, with a prominent Start workout action and one inline hint. This is the lightest option and best matches Fast Gym’s speed-focused identity.

### Three-card preview

Before Home, present three skippable cards: **Start a session**, **Log sets**, **Review progress**. This is more explanatory, but adds a step before the user reaches the product. Prefer it only if usability feedback shows people do not understand the app from the first-run Home state.

### Guided first workout

Offer an optional guided session with a few example exercises and clear “skip” controls. This can help people unfamiliar with workout trackers, but must never create fake workout data in their account. A preview should be local/demo-only unless the user explicitly chooses to start a real workout.

## First-run states and edge cases

- Treat guest and personal accounts consistently; don’t imply guest data is disposable unless that is actually true.
- If a workout is already active, resume it directly instead of showing onboarding.
- If the user has completed workouts, don’t show first-run prompts after reinstall or sign-in on a new device.
- Let users dismiss hints, and remember dismissals so they don’t return on every launch.
- Keep hints accessible with VoiceOver and usable with larger text; never rely on animation alone to explain an action.
- Explain offline saving in the moment it matters, using the existing local-save/sync status.

## How to evaluate it

Track a small funnel with privacy-conscious event names: welcome viewed, auth method selected, first session started, first exercise added, first set logged, first workout completed. Compare time to first set and the share of starters who log a set and complete a workout. Also watch sign-in abandonment and repeated dismissal of hints. The desired result is faster first value with no increase in abandoned or accidentally started sessions.

## Suggested first iteration

Start with the clearer welcome message, a single dismissible Home card, and one contextual hint for adding/logging an exercise. Add the completion success state after confirming the existing save/completion transition. Keep the three-card preview and guided workout as research prototypes until the lightweight path has been observed with new users.
