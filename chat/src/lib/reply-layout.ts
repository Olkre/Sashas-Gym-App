/** Card markers are display instructions; keep them out of copied prose/history. */
const CARD_MARKER = /^[ \t]*\[\[card:([^\]\r\n]+)\]\][ \t]*(?:\r?\n|$)/gm

export function replyText(content: string) {
  return content.replace(CARD_MARKER, "").trim()
}

export type ReplyPart =
  | { type: "text"; text: string; key: string }
  | { type: "card"; id: string; key: string }

/** Resolve only cards attached to this reply, once each, in the author's order. */
export function replyParts(
  content: string,
  cardIds: string[],
  streaming: boolean
) {
  const available = new Set(cardIds)
  const used = new Set<string>()
  const parts: ReplyPart[] = []
  let start = 0
  for (const match of content.matchAll(CARD_MARKER)) {
    const text = content.slice(start, match.index).trim()
    if (text) parts.push({ type: "text", text, key: `text-${start}` })
    const id = match[1]
    if (available.has(id) && !used.has(id)) {
      parts.push({ type: "card", id, key: `card-${id}` })
      used.add(id)
    }
    start = match.index! + match[0].length
  }
  let tail = content.slice(start)
  // A marker may arrive across many stream chunks. Never flash its syntax.
  if (streaming)
    tail = tail.replace(
      /(^|\n)[ \t]*\[(?:\[(?:c(?:a(?:r(?:d(?::[^\]\r\n]*\]?)?)?)?)?)?)?$/,
      ""
    )
  if (tail.trim())
    parts.push({ type: "text", text: tail.trim(), key: `text-${start}` })
  // Older chats and models that omit markers still show all attached cards.
  // During generation, wait for placement rather than moving cards around.
  if (!streaming) {
    for (const id of cardIds) {
      if (!used.has(id)) {
        parts.push({ type: "card", id, key: `card-${id}` })
        used.add(id)
      }
    }
  }
  return parts
}
