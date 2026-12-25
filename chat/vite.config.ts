import { resolve } from "node:path"
import { cloudflare } from "@cloudflare/vite-plugin"
import tailwindcss from "@tailwindcss/vite"
import react from "@vitejs/plugin-react"
import { defineConfig, searchForWorkspaceRoot } from "vite"

// https://vite.dev/config/
export default defineConfig({
  // cloudflare() runs worker.ts (the /api/chat proxy) inside `vite dev` too.
  plugins: [react(), tailwindcss(), cloudflare()],
  // The session card imports exercise icons from the repo's shared/ folder.
  server: {
    fs: {
      allow: [
        searchForWorkspaceRoot(process.cwd()),
        resolve(import.meta.dirname, "../shared/exercise-icons"),
      ],
    },
  },
  resolve: {
    alias: {
      "@": resolve(import.meta.dirname, "./src"),
    },
  },
})
