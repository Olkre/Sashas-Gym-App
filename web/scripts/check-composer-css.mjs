import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

// Check the actual production artifact: development skips the faulty minification path.
const assets = new URL('../dist/assets/', import.meta.url)
const paths = process.argv.slice(2)
const css = (paths.length ? paths : readdirSync(assets)
  .filter((name) => name.endsWith('.css'))
  .map((name) => fileURLToPath(new URL(name, assets))))
  .map((path) => readFileSync(path, 'utf8')).join('\n')
for (const selector of [
  '.assistant-composer',
  '.coach-home-shell .assistant-composer',
  'html[data-theme=dark] .coach-home-shell .assistant-composer',
]) {
  const rules = [...css.matchAll(/([^{}]+)\{([^{}]*)\}/g)]
    .filter((match) => match[1].trim() === selector)
  assert(rules.some((rule) => /(?:^|;)backdrop-filter:blur\(32px\)/.test(rule[2])),
    `${selector}: production CSS must retain the standard backdrop-filter`)
  assert(rules.some((rule) => /(?:^|;)-webkit-backdrop-filter:blur\(32px\)/.test(rule[2])),
    `${selector}: production CSS must retain the Safari fallback`)
}
console.log('PASS: production composer blur retained for standard and WebKit browsers')
