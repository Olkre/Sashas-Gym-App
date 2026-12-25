# Gym dashboard API

`GET /dashboard/gym` is a read-only HTTP snapshot of one SGym user's training, for the tvOS app on deployment `cheerful-egret-677`.

Site: `https://cheerful-egret-677.convex.site`

The route does not add tables, public Convex queries, or writes. Weekly muscle sets come from the same loader as `sgym_muscle_overview`.

## Environment

Set both values on the Convex deployment. Do not commit them.

```sh
npx convex env set DASHBOARD_OWNER_ID '<users document id>'
npx convex env set DASHBOARD_READ_TOKEN '<long random secret>'
```

`DASHBOARD_OWNER_ID` is the `users` table `_id` (the same id an MCP subject uses before the `|`). The route does not accept a user id, so the token cannot be pointed at someone else. Copy the id from the Convex dashboard Data page.

`DASHBOARD_READ_TOKEN` is the bearer secret. If it is unset, every request is rejected.

## Request

```sh
curl -H "Authorization: Bearer $DASHBOARD_READ_TOKEN" \
  "https://cheerful-egret-677.convex.site/dashboard/gym?now=$(date +%s000)"
```

`Authorization: Bearer <DASHBOARD_READ_TOKEN>` is required.

Optional query `now` is a millisecond timestamp that pins the rolling 7-day window. Omit it to use the server clock.

## Response

`200` JSON:

```json
{
  "updatedAt": 555,
  "ownerConfigured": true,
  "days": 7,
  "since": "2026-10-01T18:00:00.000Z",
  "latestSessionAt": "2026-10-07T18:00:00.000Z",
  "muscles": [
    {
      "id": "<muscleGroups id>",
      "name": "Pecs",
      "categoryName": "Chest",
      "directSets": 1,
      "weightedSets": 1,
      "lastTrainedAt": "2026-10-07T18:00:00.000Z"
    }
  ],
  "muscleGroups": [
    {
      "id": "<muscleGroupCategories id>",
      "name": "Chest",
      "currentSets": 1,
      "targetSets": 10,
      "remainingSets": 9
    }
  ],
  "unfinished": { "hasUnfinished": false }
}
```

- `muscles` is every muscle from the overview for the last 7 days of **completed** sessions. Blank sets are not counted. `directSets` counts sets at or above the direct-activation threshold. `weightedSets` scales each set by activation percent. `lastTrainedAt` can come from an older completed session.
- `muscleGroups` is one row per category on those muscles. `currentSets` is the category's weekly total, using the same primary-category credit as `sgym_weekly_focus`. `targetSets` is the owner's active category goal, or the category default.
- The current unfinished session is **not** mixed into those set counts. `unfinished` is the same summary as `sgym_unfinished_session`: `{ "hasUnfinished": false }`, or `{ "hasUnfinished": true, "session": { ... } }` with title, notes, exercises, and sets.
- `latestSessionAt` is `startedAt` of the newest **completed** session, or `null`.
- `updatedAt` is the newest session `updatedAt` (falling back to `startedAt`) among the overview scan, the latest completed session, and the active session. It is `null` when that user has no sessions. Clients can use it to judge staleness.
- `ownerConfigured` is `false` when `DASHBOARD_OWNER_ID` is missing or is not a `users` id. The HTTP status is still `200`, with empty `muscles` / `muscleGroups`, `latestSessionAt: null`, `updatedAt: null`, and `unfinished.hasUnfinished: false`.

## Errors

| Status | Body | When |
| --- | --- | --- |
| 401 | `{ "error": "Unauthorized" }` | Missing header, wrong token, or `DASHBOARD_READ_TOKEN` unset |
| 400 | `{ "error": "now must be a finite timestamp in milliseconds" }` | `now` is present and not a finite number |
| 404 | `{ "error": "Not found" }` | Any other path or method |

`OPTIONS /dashboard/gym` returns `204` for CORS.

## Tests

```sh
node scripts/regression/DashboardRegression.mjs
```

`npm run test:dashboard` runs the same script. `scripts/regression/MuscleOverviewRegression.mjs` covers the shared loader used by MCP.
