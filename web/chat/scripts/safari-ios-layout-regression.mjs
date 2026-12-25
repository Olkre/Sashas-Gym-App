#!/usr/bin/env node
/**
 * Structural checks for Safari / iPhone chat layout.
 * Mirrors invariants that have bitten chat UIs on Mobile Safari before.
 */
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const root = join(dirname(fileURLToPath(import.meta.url)), "..")
const html = readFileSync(join(root, "../index.html"), "utf8")
const css = readFileSync(join(root, "src/index.css"), "utf8")
const app = readFileSync(join(root, "src/App.tsx"), "utf8")
const hook = readFileSync(join(root, "src/hooks/use-visual-viewport.ts"), "utf8")

const meta = /<meta\s+name="viewport"\s+content="([^"]+)"/.exec(html)
assert.ok(meta, "viewport meta must exist")
assert.match(
  meta[1],
  /viewport-fit=cover/,
  "without viewport-fit=cover, env(safe-area-inset-*) is 0 on iOS"
)
assert.match(meta[1], /width=device-width/)

assert.match(css, /--safe-top:\s*env\(safe-area-inset-top/)
assert.match(css, /\.chat-mobile-header/)
assert.match(css, /\.chat-composer/)
assert.match(
  css,
  /padding-top:\s*max\([^;]+var\(--safe-top\)/,
  "mobile header must pad for the status bar / Dynamic Island"
)
assert.match(
  css,
  /padding-bottom:\s*max\([^;]+var\(--safe-bottom\)/,
  "composer must pad for the home indicator"
)
assert.match(
  css,
  /overscroll-behavior:\s*none/,
  "document overscroll must be disabled so the shell does not rubber-band"
)
assert.match(
  css,
  /height:\s*var\(--vv-height/,
  "shell must size to the visual viewport height"
)

assert.match(app, /chat-mobile-header/)
assert.match(app, /chat-composer/)
assert.match(app, /useVisualViewport/)
assert.match(hook, /--vv-height/)
assert.match(hook, /visualViewport/)

console.log("safari-ios-layout-regression: ok")
