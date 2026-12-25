# SGym features in FastGym

The UIKit app under `ios/` now ships as SGym 3.0, an update to the existing App Store record (bundle `com.oleksandrkre.sashasgymconvex`). See [SGym installation transition](#sgym-installation-transition). The SwiftUI app in `ios-legacy/` stays buildable for emergency 2.x fixes until 3.0 is stable.

## Feature locations

| Feature | FastGym entry point / behavior |
| --- | --- |
| Coach library and interactive responses | Coach → Previous chats; session, plan, exercise, chart, usage, target, and body-map cards were already implemented. Chat storage now uses stable account identity and migrates older login-scoped keys once. |
| Community feed and dashboard | Existing Home feed, calendar, monthly workout totals, streak, weekly body map, and targets remain. There was no separate streak-settings feature in the current native settings source to port. |
| Followers / Following | Profile → Followers / Following. Owned paginated lists, including inactive athletes; open profiles for follow/block actions, swipe followers for confirmed removal. Requires the new `users:listConnections` endpoint. |
| Apple Health | Profile → Apple Health, or the heart button in workout history. Optional automatic export after confirmed completion; bulk export is bounded to 100 recent workouts. Only valid completed workouts with logged sets export. Re-export uses the same scoped sync identifier and a higher version. |
| Widgets | Add Weekly Body Map on the Home Screen, or Weekly Training, Training Streak, and Least Trained on the Lock Screen. Live Activities remain available. Snapshots contain display data, not credentials; sign-out clears them. |
| Anatomy and colors | Profile → Preferences for anatomy; Profile → Appearance for activity color and app icon. Male/Female anatomy saves to the existing owned profile mutation and restores from an account/environment-scoped local preference while offline. Custom colors use the system color picker and update app maps and widgets. |
| Provider linking | Advanced settings → Linked sign-in options → Link Apple or Google. Both OAuth requests carry current authentication; the returned owner must match before credentials are installed. Workouts and pending writes are retained. |
| Environments | Advanced settings → Data environment. Production is the default. Switching signs out and stops the old store. Test has a separate keychain service, cache namespace, journal namespace, chat library, anatomy preference, and automatic Health-export preference. Existing production journal keys remain compatible. |
| Exercise presentation | Advanced settings → Exercise pages: Sheet, Push, Full screen, Fade. These use the existing UIKit pager and persistence. They do not copy SGym's experimental SwiftUI smooth-sheet/zoom implementation. |
| Selected Labs | Timer Ruler, plus local weight/reps and anatomy fixtures. They do not write workout data. SGym's Progressive Blur and Muscle Pills demo pages remain in the SGym project. |
| Planned target recovery | Targets, including resolved empty queues, are checkpointed in the workout journal before acknowledgment. They survive cache eviction, restart, and reauthentication to the same account. Targets remain device-local; this does not introduce cross-device plan-queue synchronization. |

## Backend and signing

Deploy `convex/users.ts` to each intended environment before distributing follower-list UI. The endpoint authenticates the current user; clients cannot request another user's relationship list. Each indexed page is bounded to 50 edges, excludes blocks in both directions and deleted users, and exposes no email or training fields. A page filtered to zero visible rows still retains its continuation cursor.

The app and widget use SGym's existing identifiers (`com.oleksandrkre.sashasgymconvex`, `com.oleksandrkre.sashasgymconvex.ExpoWidgetsTarget`) and app group `group.com.oleksandrkre.sashasgymconvex`, so SGym's existing App Store provisioning profiles apply. The checked-in entitlements cover these capabilities. Simulator signing does not establish device or Xcode Cloud provisioning.

HealthKit exports replace this app's earlier exports according to Apple's [sync-version contract](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncversion). Production exports use the bare session id as the sync identifier, exactly like SGym 2.x, so re-exporting a workout SGym 2.x already saved updates that entry instead of duplicating it. Test-deployment exports keep the scoped `host:account:session` identifier. Automatic Health failures are reported without undoing a successfully saved workout; the history export actions provide retry.

## SGym installation transition

SGym 3.0 is this app under SGym's bundle ID, team and app group, so it installs as an update over SGym 2.x and inherits its keychain access group, Apple Health permission, app-group widget data and `sgym.fyi` universal links. Widget kinds already match, so placed widgets stay.

`SGymLegacyMigration` (run once from `AppDelegate` before any scene restores a session):

- Moves SGym 2.x's keychain session (service `com.oleksandrkre.sashasgymconvex.auth`, account `currentSession`, or the older `SashasGym.authSession` defaults value) into this app's keychain as a personal session, then deletes the old item. A session from SGym's guest button (`test@gmail.com`) stays the shared account. Sessions from SGym's test deployment are not moved. If the keychain is unavailable (device locked) or the save fails, it retries next launch.
- Copies the weight unit and Apple Health auto-export setting when this app has no value yet. Activity color and body-map anatomy already live in the shared app group under the same keys.

Not carried over: SGym 2.x coach chat history (stored on device), and any unsynced edits to a workout in progress at the moment of the update (the workout itself is on the server). `SGymLegacyMigrationTests` covers the migration.

## Validation

Run from the repository root:

```sh
node ios-legacy/scripts/FastGymConnectionsRegression.mjs
node ios-legacy/scripts/SessionInviteRegression.mjs
npx tsc -p convex/tsconfig.json --noEmit
xcodebuild -project ios/FastGym.xcodeproj -scheme FastGym \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -collect-test-diagnostics never \
  -skip-testing:FastGymTests/SetEditorMotionTests/testLastRemovalDoesNotInsertLabelOrReflowAgainAfterStoreUpdate test
```

The skipped set-removal test asserts that no particle overlay exists, conflicting with the already-implemented dissolve. It fails against unchanged HEAD as well as this change. Do not interpret the exclusion as a fully passing unfiltered suite.

`CarryoverFeaturesTests` covers deployment and account isolation, preserved production keys, provider identity rejection, durable planned targets and failed disk saves, Health metadata conversion, widget cleanup/stale-store rejection, anatomy propagation, and owned chat migration. Tests use fixtures; they do not create or edit live workouts. Exercise-form previews now return the profile queried during startup.

A local anonymous Convex development deployment validates the backend without touching production. It requires a supported Node runtime for this repository's existing Node actions. Authenticated Apple/Google linking, Apple Health authorization/export, widget presentation and refresh on a locked device, account/environment switching with real credentials, and distribution signing still require device/release checks.
