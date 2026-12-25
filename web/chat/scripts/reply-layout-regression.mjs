import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import ts from "../../node_modules/typescript/lib/typescript.js"

const source = await readFile(
  new URL("../src/lib/reply-layout.ts", import.meta.url),
  "utf8"
)
const code = ts.transpileModule(source, {
  compilerOptions: {
    module: ts.ModuleKind.ESNext,
    target: ts.ScriptTarget.ES2023,
  },
}).outputText
const { replyParts, replyText } = await import(
  `data:text/javascript;base64,${Buffer.from(code).toString("base64")}`
)
const summarize = (parts) =>
  parts.map((part) => (part.type === "text" ? part.text : `card:${part.id}`))

const content =
  "Your strength is increasing.\n\n[[card:lift-1]]\n\nKeep the next session steady.\n\n[[card:load-1]]\n\nTake a rest day."
assert.deepEqual(summarize(replyParts(content, ["load-1", "lift-1"], false)), [
  "Your strength is increasing.",
  "card:lift-1",
  "Keep the next session steady.",
  "card:load-1",
  "Take a rest day.",
])
assert.deepEqual(
  summarize(
    replyParts(
      "Intro\n\n[[card:a]]\n\n[[card:a]]\n\n[[card:unknown]]\n\nEnd",
      ["a", "b"],
      false
    )
  ),
  ["Intro", "card:a", "End", "card:b"]
)
assert.deepEqual(summarize(replyParts("Saved reply.", ["a", "b"], false)), [
  "Saved reply.",
  "card:a",
  "card:b",
])
assert.deepEqual(summarize(replyParts("Writing…", ["a"], true)), ["Writing…"])
const marker = "[[card:lift-1]]"
for (let i = 1; i < marker.length; i++) {
  assert.deepEqual(
    summarize(replyParts(`Intro\n\n${marker.slice(0, i)}`, ["lift-1"], true)),
    ["Intro"],
    `partial marker ${i}`
  )
}
assert.deepEqual(
  summarize(replyParts(`Intro\n\n${marker}`, ["lift-1"], true)),
  ["Intro", "card:lift-1"]
)
assert.equal(
  replyText(content),
  "Your strength is increasing.\n\n\nKeep the next session steady.\n\n\nTake a rest day."
)
assert.deepEqual(replyParts("", [], false), [])
assert.deepEqual(
  summarize(replyParts("Plain text without visuals.", [], false)),
  ["Plain text without visuals."]
)
console.log("Reply layout regression checks passed")
