// @ts-check
import { defineConfig } from "astro/config";
import { fileURLToPath } from "node:url";
import { loadEnv } from "vite";

import cloudflare from "@astrojs/cloudflare";
import react from "@astrojs/react";

import tailwindcss from "@tailwindcss/vite";

const env = loadEnv("production", process.cwd(), "");
const convexUrl = env.VITE_CONVEX_URL?.trim();
let parsedConvexUrl;
try { parsedConvexUrl = new URL(convexUrl); } catch {}
if (!parsedConvexUrl || parsedConvexUrl.protocol !== "https:" || parsedConvexUrl.username || parsedConvexUrl.password || parsedConvexUrl.pathname !== "/" || parsedConvexUrl.search || parsedConvexUrl.hash) {
  throw new Error("Set VITE_CONVEX_URL to an HTTPS Convex deployment origin in landing/.env or the build environment.");
}

// https://astro.build/config
export default defineConfig({
  adapter: cloudflare(),
  integrations: [react()],

  vite: {
    // muscle-map is imported from outside the Astro src tree. Explicitly define
    // its public Vite config so the client bundle receives the landing site's
    // Convex deployment URL too.
    define: {
      "import.meta.env.VITE_CONVEX_URL": JSON.stringify(convexUrl.replace(/\/$/, "")),
    },
    plugins: [tailwindcss()],
    // Dev only: serve the web app from sgym.fyi under /app, so the hero's live
    // web app variant is same-origin here as it is in production.
    server: {
      proxy: {
        // WEB_APP_ORIGIN=http://127.0.0.1:5173 tries a local web dev server instead.
        "/app": { target: process.env.WEB_APP_ORIGIN || "https://sgym.fyi", changeOrigin: true, ws: true },
      },
    },
    resolve: {
      // Prevent "Cannot read properties of null (reading 'useState')" when multiple
      // dependency paths resolve different React copies into the client bundle.
      alias: {
        react: fileURLToPath(new URL("./node_modules/react", import.meta.url)),
      },
      dedupe: ["react", "react-dom"]
    },
    optimizeDeps: {
      exclude: ["@fontsource-variable/geist"]
    },
    ssr: {
      external: ["@fontsource-variable/geist"]
    }
  }
});
