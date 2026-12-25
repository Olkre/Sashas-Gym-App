# SGym marketing site

This Astro app is the public marketing website served at `https://sgym.fyi/`. It deploys as the `gymapplanding` Cloudflare Worker. The SGym web gateway in `../web/` routes requests to that Worker through its `LANDING` service binding.

## Local development

From the SGym repository root, initialize the body-map source submodule:

```sh
git submodule update --init --recursive
npm ci --prefix landing/body-map
```

Then run the landing app:

```sh
cd landing
npm ci
npm run dev
```

`npm run build` creates a production build. `npm run preview` serves the built Worker locally, and `npm run deploy` builds and deploys the `gymapplanding` Worker using Wrangler credentials configured on your machine.

Copy `.env.example` to `.env` and set `VITE_CONVEX_URL` to your own HTTPS Convex deployment origin before starting or building the site. Hosted builds require the `VITE_CONVEX_URL` GitHub Actions secret. Missing or invalid configuration stops the build. `PUBLIC_CLOUDFLARE_WEB_ANALYTICS_TOKEN` enables Cloudflare Web Analytics; the site omits the analytics script when the variable is unset.

## Hero phone

The hero's 3D phone (`src/components/marketing/PhoneHero.astro`, `phone-hero.ts`) is a real-time port of the App Store header video in `../tools/appstore-video/`, with the same loop in `phone-hero-timeline.ts`. Its screen clips in `public/hero/*.mp4` are the header video's simulator recordings at 804 × 1748, 30 fps, with the clean dark status bar baked in. The phone model in `public/models/iphone.glb` is CC BY 4.0 (see `public/models/ATTRIBUTION.txt`); the footer credits it.
