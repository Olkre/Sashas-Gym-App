# Next exercise suggestions

Status: built for the iOS app and Convex, deployed to production on November 16, 2026. Android is not started. See [Implementation](#implementation) for where each part lives and what differs from the original proposal.

## Goal

Suggest the exercise a person is most likely to want next, at the two moments they have to decide:

- when they open the app and have not started a workout, and
- when they finish an exercise during a workout.

A suggestion should come from this person's habits and weekly training gaps first. A single social suggestion may follow those only while the person and someone they follow both have active workouts. Completed community workouts and global popularity never fill the row. Every card explains its source in one line.

## What exists today

`sessionCoach:suggestions` in `convex/sessionCoach.ts` already does part of this:

- It counts direct sets per muscle over the last 7 days, including the workout in progress. A set is direct when the exercise activates the muscle at 50% or more.
- It lists muscles under 10 direct sets this week, and for each one the exercises the person has done most for it in the last 90 days.
- For a muscle the person has never trained, it falls back to `exercisePopularityCache`, a ranking of exercises by distinct users over the last 30 days that a cron job refreshes.

The iOS app shows the result only in the weekly overview inside a workout (`CoachSuggestionsView`).

What is missing:

- No habit sequences. It does not know that overhead triceps extensions usually follow bench press.
- No recovery check. A muscle trained hard yesterday can still be suggested.
- No single "next" pick. It returns up to six muscles with three exercises each.
- Nothing on Home, and nothing that appears at the moment an exercise is finished.

## The three sources

| Source | Rule | Label on the card |
| --- | --- | --- |
| Habit | Exercise B is suggested after exercise A when B has followed A at least 3 times in the last 90 days, and B follows A in at least 40% of the workouts that contain A. Newer workouts count more (weight halves every 30 days). | "You usually do this after Bench Press" |
| Gap | Pick the muscle with the largest weekly shortfall, scaled by recovery, then the exercise the person has done most for that muscle. | "Rear delts · 2 of 10 sets this week" |
| Others | At most one exercise from a followed person's active workout, only during the caller's verified active workout. The other workout must have started in the last 12 hours. Existing muscle, recovery, and 14-day unseen filters still apply. | "Maks · Training now" |

### Habit details

- A pair is counted from exercise order within a workout: A at position n, B at position n + 1.
- If the habitual follower is already in the workout, continue along the chain and suggest what usually follows it.
- On Home, where there is no previous exercise, the habit is the opener: the exercise the person most often does first on this weekday.

### Gap details

- Shortfall is the weekly target minus direct sets this week. The target is the person's own weekly target for that muscle when they have one, otherwise 10 sets.
- Recovery scales the shortfall by time since the muscle was last trained: 0 under 48 hours, rising to 1 at 72 hours.
- Muscles in the same category as what is being trained today get a 1.5× boost, so a chest day suggests a lagging shoulder muscle before calves.

### Filters applied to all three

An exercise is never suggested when:

- it is already in the workout,
- it is archived,
- the person dismissed it during this workout, or
- its primary muscle got 6 or more direct sets in an earlier workout within the last 48 hours, or
- it, or another exercise with the same primary muscle, was done in an earlier workout today (the person's local day; the last 16 hours when the time zone is unknown).

## Ordering

1. Habit, when a pair qualifies.
2. Gap. This slot is always filled when any muscle is short, so the list never becomes only habits.
3. At most one live social suggestion, only when both people have active workouts.

A person with no history has no habit or gap picks. Before starting a workout, the row stays hidden instead of filling with community popularity. During a workout, it can show a single eligible live social suggestion.

## Workflow

1. **Home, no workout live.** A "Start with" row of personal cards: the usual opener and training-gap picks. Tapping a card starts a workout with that exercise added.
2. **During an exercise.** Nothing is shown, so logging sets is not interrupted.
3. **Exercise finished.** An exercise counts as finished when the person has logged their usual number of sets for it: the median of the last 5 times they did it, or 3 if they have not done it before. A "Next" strip then slides in under that exercise, with one large card and two or three smaller alternates.
4. **Card tapped.** The exercise is added with last time's sets prefilled. The strip collapses until that exercise is finished.
5. **Near the usual length.** Once the workout reaches the person's typical exercise count, the strip leads with "That's your usual 6 · Finish".

## Learning from responses

- Swiping a card away hides that pairing for 30 days.
- A card shown and ignored three times drops out until the pattern shows up in the person's history again.
- Accepting a suggestion needs no special handling: the exercise lands in the workout and strengthens the pair the next time history is counted.

## Implementation

| Part | File |
| --- | --- |
| Ranking rules (pure functions, all thresholds in `NEXT_EXERCISE_RULES`) | `convex/nextExerciseRanking.ts` |
| Query that loads history and calls the rules | `sessionCoach:nextExercise` in `convex/sessionCoach.ts` |
| Client model, when to show, reason text, dismiss memory | `ios/FastGym/NextExercises.swift` |
| Home "Start with" row | `HomeViewController.renderStartWith` |
| Workout "Next" row (footer under the exercise list) | `SessionViewController.updateNextStrip` |
| Rule and privacy checks | `ios-legacy/scripts/NextExerciseRankingRegression.mjs` |
| Client unit tests | `ios/FastGymTests/NextExercisesTests.swift` |

Differences from the proposal above:

- **Hiding the row** is also on the device: the header's close button hides it for the current workout, and the workout's ⊞ menu has a "Suggestions" toggle that turns off "Start with" and "Next" everywhere (`NextExerciseSettings`).
- **Dismissals live on the device**, in `UserDefaults` (`NextExerciseMemory`), not in a Convex table. The client sends them as `excludeExerciseIds`. This avoids a schema change, but they don't follow the person to another device.
- **Tapping a card** adds the exercise and opens it, like tapping a catalog card. Last time's sets are not prefilled yet; the card's data includes them (`lastSets`) for when that is added.
- **Once a workout has an exercise, gap picks are limited to two**, one per body area. **Home and an empty workout request up to six personal suggestions**: they first spread gap picks across body areas, then fill remaining slots with familiar alternatives for recovered muscles. Dismissal, same-day and recovery filters still apply; community popularity is never used to fill the row.
- **The weekday opener** needs 2 repeats on that weekday instead of 3. If none qualifies, it falls back to the overall usual opener (3 repeats).
- **"Others" from followed people** uses only their current active workout, started within the last 12 hours. The query first verifies the caller's owned active workout; no caller session or an invalid/completed/foreign session disables social reads. Blocked people (either direction) and private profiles stay excluded, and only display names are returned.
- **Live updates** keep the workout's next-exercise query subscribed, so a social card disappears when the other workout ends. Empty active workouts send their session ID too. Home filters out social cards, and the client requires an explicit `isLive` flag to avoid relabeling older server responses as live.
- **The Home row** is a movable Home section like the others (id `startWith`) and sits under the calendar by default.

Run the rule checks with:

```sh
node ios-legacy/scripts/NextExerciseRankingRegression.mjs
npx vitest run --config vitest.next-exercise.config.ts
```

## Open questions

- Should the Home row appear when a workout is already live, or only the Continue bar?
- Is 48 hours the right recovery window for every muscle, or should small muscles recover faster?
- Is the 12-hour cutoff appropriate for stale active workouts?
