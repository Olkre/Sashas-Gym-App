# SGym open-source setup and release checklist

SGym’s first public release should let a contributor create an account on a fresh backend, log an exercise and a set, finish a workout, and find it in History. The web app is the quickest way to try that flow. The iOS and Android apps use the same Convex backend.

The iOS app also offers an [account-free strength workout log](../ios/README.md#account-free-workout-log) directly from the welcome screen.

## Run the web app on your own development backend

Use Node.js and npm. The web deployment workflow uses Node.js 22. Start from a clone of the repository and run these commands at its root.

```sh
npm ci
npm run convex:dev
```

Select a new Convex development deployment that you own. Confirm the deployment selection before running commands that write configuration or data. The Convex CLI displays the deployment URL. Leave it running while developing.

In another terminal, finish the environment setup for the same deployment. The repository already contains the Convex Auth source files. Follow the [Convex Auth manual setup](https://labs.convex.dev/auth/setup/manual) to generate fresh signing material and set `JWT_PRIVATE_KEY` and `JWKS`. Set `SITE_URL` to the deployment’s HTTP actions origin and set the local web return URL as follows.

```sh
npx convex env set SITE_URL https://your-deployment.convex.site
npx convex env set WEB_SITE_URL http://localhost:5173/app
npm ci --prefix chat
npm ci --prefix web
cp -n web/.env.example web/.env.local
```

Set `VITE_CONVEX_URL` in `web/.env.local` to the deployment URL printed by the CLI. The `chat` install supplies the embedded chat UI’s dependencies. Start Vite from the root.

```sh
npm run dev --prefix web
```

Open [the training app](http://localhost:5173/app/). Create a test account using email and password. With an empty catalog, make an exercise from the exercise library and add it to a new workout. Log one set, finish the workout, reload the app, and confirm it appears in History. Use a fresh email and a unique password.

| Configuration | Where it belongs | Purpose |
| --- | --- | --- |
| `VITE_CONVEX_URL` | `web/.env.local` or the web build environment | Convex queries, mutations, actions and sign-in. |
| `VITE_CONVEX_SITE_URL` | Same web configuration | HTTP routes such as Coach streams and generated exercise images. Set explicitly when the HTTP origin differs from the default Convex Cloud convention. |
| `SITE_URL`, `WEB_SITE_URL` | Convex deployment environment | Trusted redirect destinations. |
| `CONVEX_URL`, `CONVEX_SITE_URL` | Convex deployment environment | Deployment origins used by the MCP and OAuth HTTP endpoints; no production fallback is provided. |
| `JWT_PRIVATE_KEY`, `JWKS` | Convex deployment environment | Convex Auth signing and verification. |
| `OPENROUTER_API_KEY` | Convex deployment environment | Optional AI features, including Coach and icon generation. |
| `VITE_POSTHOG_PROJECT_TOKEN`, `VITE_POSTHOG_HOST` | Web build environment | Optional browser analytics. Leave unset for local development. |

To enable Coach, add `OPENROUTER_API_KEY` through your deployment’s environment settings. Values prefixed with `VITE_` are shipped to the browser. Keep provider keys and other secrets in the deployment environment. Apple and Google sign-in require their own provider setup.

Android requires build-time backend URLs through `sgym.convexUrl` and `sgym.convexTestUrl`. See the [Android setup](../android/README.md). The [iOS setup](../ios/README.md) requires explicit production and test deployment URLs. In-app custom connections and a supported Docker-based installation are still planned.

## Before publishing

- [x] Stage removal of the known backup archives from the next repository snapshot and keep the local copies ignored.
- [x] Add `npm run check:public-history` to detect those paths in tracked files or reachable history.
- [x] Require the hosted web workflow to supply its Convex URL explicitly. Allow a separate HTTP endpoint for web Coach and exercise images.
- [x] Prepare fresh publication history, run the known export path check and scan for common secret patterns. Review personal data before adding new files; automated scans cannot identify everything.
- [x] Choose AGPL-3.0-only for Sasha’s Gym’s own code.
- [ ] Continue reviewing redistribution rights and applicable notices for all bundled assets and dependencies; see [third-party notices](../THIRD_PARTY_NOTICES.md). Form-check recordings and the SND01 sound pack are excluded.
- [ ] Review App Store distribution terms and decide whether any additional permission or contributor agreement is needed.
- [ ] Audit hosted defaults in native apps, Workers, analytics, OAuth, and owner-only features. Make fork configuration explicit.

## First self-hosting milestone

- [ ] Add a reproducible bootstrap for Convex Auth and an idempotent exercise seed with redistributable data. Use synthetic workout fixtures for demonstrations.
- [ ] Add a supported self-hosted Convex setup with documented HTTP and database URLs. Verify it from a clean clone.
- [ ] Add **Settings → Connections** and a pre-sign-in entry point. Let users enter both Convex URLs and test the connection. Scope credentials, caches and queued workouts to the chosen deployment. Test switching with pending offline writes.
- [ ] Add optional in-app OpenRouter BYOK. Scope each key to its owner and provider endpoint, use native secure storage where appropriate, and document what the selected backend receives. Keep installation-wide keys in the server environment. Start with a known provider endpoint before supporting arbitrary compatible endpoints.
- [ ] Show clear feature availability when AI, OAuth, or analytics are unconfigured. Verify the core workout flow with optional services disabled.

## After the first working release

- [ ] Add screenshots, contribution and security reporting guides, issue templates, and a public roadmap.
- [ ] Add pull request checks for web, Convex and native builds, with a fresh-install smoke test.
- [ ] Publish versioned releases, a changelog, and a client/backend compatibility guide.
- [ ] Document backup, restore, migrations, and which services receive workout data.
- [ ] Verify data export and add import for moving between deployments.
