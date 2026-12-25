# Changelog

All notable changes to Sasha's Gym are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed

- Web: the demo sign-in sheet now receives the detail-page theme tokens its buttons use, preserving the accent primary button and readable secondary button in light and dark themes.

### Added

- Coach renders Mermaid XY charts on iOS, Android, and web, including common axis and header variants.

- Fast Gym: swipe a logged set left to also reveal a speech-bubble button
  that adds or edits the set's note, next to Plates and Remove. The note
  shows under the row as before, and clearing the text removes it. Set notes
  are now limited to 200 characters when typed on iOS, Android, and web
  (with a counter on iOS and Android); longer notes already saved still show
  and sync. No backend change.
- Badges: plate-milestone badges (Bench, Squat, Deadlift, Overhead press) now
  show the loaded barbell in its setting instead of an exercise glyph: on a
  bench's uprights, in a squat rack, on a lifting platform, or on press stands.
  The plates per side match the plate calculator's breakdown (185 lb is a 45 and
  a 25 a side) and use its colours; heavy loads like 585 lb get thinner plates
  so they fit the card. Earned badges show the plates in colour. Unearned ones
  are grey, with the plates already lifted filled in and the rest outlined. On
  Fast Gym, Android, and web.
- Coach can now read and log body weight. The new `sgym_get_body_weight` tool
  returns the latest weigh-in (with date, unit, previous entry, and recent
  trend) so BMI and similar questions no longer say no weight is saved, and
  `sgym_set_body_weight` logs a weigh-in, in lb or kg, when you tell Coach your
  weight. Entries go through the app's weigh-in validation and show up in
  weight progress. Both are also available over MCP. Backend only, so it needs
  a Convex deploy and no app update.
- Added a "Last used" badge on the sign-in option (Google, Apple, or email) this
  device signed in with last, on web and Android. It is stored on the device and
  survives sign-out. Fast Gym on iOS already had it.
- Added silent session renewal on web, Android, and iOS. Web and Android send
  refreshed tokens through their existing Convex connection. Transient failures
  retry with backoff, and a refused refresh token returns the app to sign-in.
- Fast Gym: hold, cardio, and activity sets now look and work like lifting
  sets. The time and Quality, Effort, or Distance values sit in the same row
  with Copy and Remove, scrub with the same bubble and haptics (a hold moves in
  5 s steps and reads as m:ss), and open a wheel, Start/Stop stopwatch, and
  slider when tapped. Every logged set can also take a note, from the open
  editor, a long press, or VoiceOver; it shows under the row and in history.
- Added app-version tracking: each client (Fast Gym, the previous SwiftUI app,
  Android, web) reports its platform, version, build, and OS version when it
  starts, signs in, or returns to the foreground, at most once a day per build.
  The owner can see every user's version at `/app/admin/app-versions` on web or
  with the `sgym_app_versions` MCP tool; both are refused for other accounts.
- Added a per-user **Use Jev fast router** option to Coach chat.
- Added support for the paginated recent-sessions response used by the home
  screen and sessions list.
- Added workout logging to the web app: **Start session** now opens a live
  session page (break timer, editable start time, end confirmation, set sheet,
  and exercise catalog), and completed sessions can be edited in place from
  the session page, matching the iOS session screens.

### Changed

- Settings search on Fast Gym, Android, and web is now fuzzy and typo-tolerant.
  "Bosy weight", "bodywieght", and "wieght" find Body weight, and typos such as
  "lanugage" or "exprot" find their settings. Words are matched by prefix,
  substring, subsequence, and a bounded Damerau-Levenshtein distance (one typo
  up to four letters, two beyond), ignoring case and accents. Exact matches rank
  above prefix, substring, and fuzzy ones, and titles above keywords. Body
  weight, Weight unit, Height unit, and Training setup gained keywords such as
  bodyweight, weigh-in, and BMI. "Ask Coach" stays below the results.
- Strength percentile now fills in the sex category and body weight when it
  opens, on Fast Gym, Android, and web. Sex comes from the profile's body-map
  anatomy setting and body weight from the latest logged weigh-in, converted to
  your weight unit; a field with no saved value stays empty, and Compare is
  enabled as soon as everything required is filled. The fields stay editable,
  and edits are kept only in the sheet's own saved answers, never written to the
  profile or the weigh-in log. The app stores no birthday, so age is still
  optional and manual. Web no longer keeps showing an old weight once a newer
  weigh-in is logged.
- Fast Gym: in the exercise log sheet, the Recommended next and Strength
  percentile chips now sit side by side in one left-aligned row under Add set,
  so there is less space above Previously. When they don't fit the width they
  move to separate lines instead of being squeezed. Web already wraps these
  chips inline, and Android's log screen has no such chips, so nothing changes
  there.
- Fast Gym: the Gym check-in button on the live workout screen now hides, with a
  smooth fade and no layout jump, as soon as the workout has an exercise, and
  comes back if every exercise is removed. Android and web have no Gym check-in
  button, so nothing changes there.
- Raised the Convex Auth session lifetimes (`convex/authLifetimes.ts`): a session
  now stays signed in for up to 365 days, or 180 days without use, instead of the
  library's 30-day cap. Access tokens still last one hour. New sign-ins after
  deployment receive the longer cap. Existing sessions keep their original cap.
- Plate calculator haptics on Fast Gym and Android: a light tap when a plate
  goes on, a softer one when it comes off, a tick on Undo, a medium tap on
  Clear, a success pulse on Use, and a warning when the bar can't take another
  plate (that plate now answers the tap instead of being inert).
- Fast Gym: a suggested set can open the plate calculator by swiping it left.
  Use changes the suggestion's weight only; the check still accepts it.
- Improved the create-exercise sheet layout, including muscle-map sizing and
  content measurement across different device heights.
- Refined session completion refreshes so the finished workout appears without
  re-triggering active-session restoration.

### Fixed

- Fast Gym's **Start** button no longer silently does nothing. It now starts or
  continues the workout, or explains why it can't and offers to sign in again,
  retry the connection, retry sync, or discard a stuck unsynced change after
  confirmation. A queued write that fails for a non-network reason is retried
  automatically with backoff instead of halting sync indefinitely.
- Fast Gym no longer sends `local-<UUID>` workout ids to the server (for
  example `sessionInvites:state`); those calls wait until the id is synced.
- Refused or expired refresh tokens now sign out once with a sign-in prompt
  instead of being retried, and transient refresh failures back off. Android
  clears the stored session on a definitive refusal and keeps it on transient
  errors.
- Fast Gym: the plate calculator opened from a collapsed set's swipe action or
  menu started at 100 lb with 8 reps instead of the set's weight, because the
  set's rulers had not loaded yet. It now opens on the set's own weight.
- Restored visible session exercise cards on active workouts by giving the
  swipe-to-remove `List` an explicit height inside the session `ScrollView`.
- Selected Xcode 26.x on TestFlight CI so the iOS 26 SDK is available instead
  of the runner default Xcode 16.4.
- Corrected muscle-usage exercise set values when building session summaries.

