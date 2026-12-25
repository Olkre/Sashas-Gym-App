/**
 * Text files sent with a Coach message. The bubble shows their names; Coach
 * receives their text after the typed message. Same format and limit as iOS
 * (ios/FastGym/CoachAttachments.swift), so a chat reads the same everywhere.
 */
export type TextAttachment = { name: string; text: string }

/** Leaves room under the server's 16,000-character message limit. */
export const ATTACHMENT_MESSAGE_LIMIT = 15_800
export const ATTACHMENT_ONLY_MESSAGE = "Here is my workout data."
export const ATTACHMENT_ACCEPT = ".csv,.tsv,.txt,.json,.md,text/plain,text/csv,text/tab-separated-values,application/json"
const MAX_FILE_BYTES = 2 * 1024 * 1024
/** iOS labels text read from a screenshot this way; the bubble shows the file name. */
const SCREENSHOT_SUFFIX = " (text read from the screenshot)"

export async function readTextAttachment(file: File): Promise<TextAttachment> {
  if (file.size > MAX_FILE_BYTES) throw new Error("Files must be 2 MB or smaller")
  const text = await file.text()
  if (text.includes("\u0000")) throw new Error("Attach a CSV or text file")
  return { name: file.name, text }
}

/** Each file under a `--- name ---` header, cut to fit one message. */
export function combinedAttachmentText(attachments: readonly TextAttachment[], typed = "") {
  const parts: string[] = []
  let remaining = Math.max(0, ATTACHMENT_MESSAGE_LIMIT - typed.length - 2)
  let truncated = false
  for (const attachment of attachments) {
    const text = attachment.text.trim()
    if (!text) continue
    const header = `--- ${attachment.name} ---\n`
    if (remaining <= header.length + 20) {
      truncated = true
      break
    }
    let body = text
    if (header.length + body.length > remaining) {
      body = body.slice(0, remaining - header.length)
      truncated = true
    }
    parts.push(header + body)
    remaining -= header.length + body.length
  }
  return { text: parts.join("\n\n"), truncated }
}

/** What Coach receives: the typed message followed by any attachment text. */
export function requestContent(content: string, attachedText?: string) {
  return attachedText ? `${content}\n\n${attachedText}` : content
}

/**
 * Splits a saved user message back into typed text and attachment text. The
 * server stores them joined (see `requestContent`); this recovers the names
 * for the bubble on any device.
 */
export function splitAttachmentText(content: string): { content: string; attachmentNames?: string[]; attachedText?: string } {
  const match = /^([\s\S]*?)\n\n(--- [^\n]+ ---\n[\s\S]*)$/.exec(content)
  if (!match) return { content }
  const attachedText = match[2]
  const attachmentNames = [...attachedText.matchAll(/(?:^|\n\n)--- ([^\n]+) ---\n/g)]
    .map((header) => header[1].endsWith(SCREENSHOT_SUFFIX) ? header[1].slice(0, -SCREENSHOT_SUFFIX.length) : header[1])
  return { content: match[1], attachmentNames, attachedText }
}
