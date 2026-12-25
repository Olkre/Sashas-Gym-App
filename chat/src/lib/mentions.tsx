import * as React from "react"
import type { Element, ElementContent, Root, RootContent, Text } from "hast"

/** One chip in a run of text, as the host's matcher found it. */
export type MentionSpan = {
  from: number
  to: number
  className: string
  /** CSS custom properties for the chip, such as its icon URL. */
  style?: Record<string, string>
}

/** Finds exercise, muscle and equipment names in text (supplied by the host). */
export type MentionFinder = (text: string) => MentionSpan[]

/** Plain text with the host's mention chips drawn inline, as in the composer. */
export function MentionText({ text, find }: { text: string; find?: MentionFinder }) {
  if (!find) return <>{text}</>
  const parts: React.ReactNode[] = []
  let at = 0
  for (const span of find(text)) {
    if (span.from < at) continue
    if (span.from > at) parts.push(text.slice(at, span.from))
    parts.push(
      <span key={span.from} className={span.className} style={span.style as React.CSSProperties}>
        {text.slice(span.from, span.to)}
      </span>
    )
    at = span.to
  }
  if (at < text.length) parts.push(text.slice(at))
  return <>{parts}</>
}

/** Code, links and chips already drawn keep their text as it is. */
const SKIP = new Set(["code", "pre", "a", "script", "style", "svg"])

function splitText(node: Text, find: MentionFinder): ElementContent[] {
  const text = node.value
  const out: ElementContent[] = []
  let at = 0
  for (const span of find(text)) {
    if (span.from < at) continue
    if (span.from > at) out.push({ type: "text", value: text.slice(at, span.from) })
    out.push({
      type: "element",
      tagName: "span",
      properties: {
        className: span.className.split(/\s+/),
        style: Object.entries(span.style ?? {})
          .map(([key, value]) => `${key}: ${value}`)
          .join("; "),
      },
      children: [{ type: "text", value: text.slice(span.from, span.to) }],
    })
    at = span.to
  }
  if (!out.length) return [node]
  if (at < text.length) out.push({ type: "text", value: text.slice(at) })
  return out
}

function visit(parent: Root | Element, find: MentionFinder) {
  const next: (RootContent | ElementContent)[] = []
  for (const child of parent.children) {
    if (child.type === "text") next.push(...splitText(child, find))
    else {
      if (child.type === "element" && !SKIP.has(child.tagName)) visit(child, find)
      next.push(child)
    }
  }
  parent.children = next as typeof parent.children
}

/**
 * A rehype plugin that draws mention chips in rendered Markdown. Text is
 * matched one node at a time, so a name split by formatting stays plain.
 */
export function rehypeMentions(find: MentionFinder) {
  return () => (tree: Root) => visit(tree, find)
}
