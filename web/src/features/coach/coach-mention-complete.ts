import { Prec, type EditorState } from '@codemirror/state'
import { Decoration, EditorView, keymap, ViewPlugin, WidgetType, type DecorationSet, type ViewUpdate } from '@codemirror/view'
import { normalizeMention } from './coach-mention-matching'

export type MentionCompletion = { text: string; rank: number }

type Suggestion = { from: number; to: number; text: string; rest: string }

const MAX_WORDS = 4
const word = /[\p{L}\p{N}'’-]/u

class GhostWidget extends WidgetType {
  constructor(readonly rest: string) { super() }
  eq(other: GhostWidget) { return other.rest === this.rest }
  toDOM() {
    const ghost = document.createElement('span')
    ghost.className = 'coach-mention-ghost'
    ghost.setAttribute('aria-hidden', 'true')
    ghost.textContent = this.rest
    const key = document.createElement('kbd')
    key.className = 'coach-mention-ghost-key'
    key.textContent = 'tab'
    ghost.append(key)
    return ghost
  }
  ignoreEvent() { return false }
}

/**
 * Inline ghost-text completion for mention names ("rear de" → "rear delt fly"),
 * accepted with Tab. Prefers the longest typed phrase that still matches.
 */
export function mentionCompletion(candidates: MentionCompletion[]) {
  const entries = [...new Map(candidates.map(c => [normalizeMention(c.text), c])).entries()]
    .map(([key, c]) => ({ key, ...c }))
    .sort((a, b) => a.rank - b.rank || a.key.length - b.key.length || a.key.localeCompare(b.key))

  function suggest(state: EditorState): Suggestion | null {
    const { main } = state.selection
    if (!main.empty || !entries.length) return null
    const line = state.doc.lineAt(main.head)
    const after = line.text.charAt(main.head - line.from)
    if (after && word.test(after)) return null
    const before = line.text.slice(0, main.head - line.from)
    if (!before || !word.test(before.at(-1)!)) return null

    // Word starts, scanning back from the cursor, so "rear de" is tried before "de".
    const starts: number[] = []
    for (let i = before.length - 1; i >= 0 && starts.length < MAX_WORDS; i--) {
      if (/\s/.test(before[i]) && i + 1 < before.length && !/\s/.test(before[i + 1])) starts.push(i + 1)
      else if (i === 0) starts.push(0)
    }
    for (const start of starts.reverse()) {
      const typed = before.slice(start)
      const query = normalizeMention(typed)
      if (query.length < (query.includes(' ') ? 4 : 3)) continue
      const match = entries.find(entry => entry.key.length > query.length && entry.key.startsWith(query))
      if (!match) continue
      const full = /\p{Lu}/u.test(typed) ? match.text : match.text.toLowerCase()
      const rest = full.slice(typed.length)
      if (!rest || normalizeMention(typed + rest) !== match.key) continue
      return { from: line.from + start, to: main.head, text: full, rest }
    }
    return null
  }

  const plugin = ViewPlugin.fromClass(class {
    suggestion: Suggestion | null
    decorations: DecorationSet
    constructor(view: EditorView) {
      this.suggestion = view.hasFocus ? suggest(view.state) : null
      this.decorations = this.build()
    }
    update(update: ViewUpdate) {
      if (!update.docChanged && !update.selectionSet && !update.focusChanged) return
      const typing = update.transactions.some(tr => tr.isUserEvent('input.type') || tr.isUserEvent('delete'))
      // Only offer while typing; moving the caret around keeps whatever was showing at that spot.
      this.suggestion = update.view.hasFocus && !update.view.composing && (typing || (this.suggestion && !update.docChanged))
        ? suggest(update.state)
        : null
      this.decorations = this.build()
    }
    build() {
      const s = this.suggestion
      return s ? Decoration.set([Decoration.widget({ widget: new GhostWidget(s.rest), side: 1 }).range(s.to)]) : Decoration.none
    }
  }, { decorations: value => value.decorations })

  const accept = (view: EditorView) => {
    const s = view.plugin(plugin)?.suggestion
    if (!s) return false
    view.dispatch({
      changes: { from: s.from, to: s.to, insert: s.text },
      selection: { anchor: s.from + s.text.length },
      userEvent: 'input.complete',
      scrollIntoView: true,
    })
    return true
  }
  const dismiss = (view: EditorView) => {
    const value = view.plugin(plugin)
    if (!value?.suggestion) return false
    value.suggestion = null
    value.decorations = Decoration.none
    view.dispatch({}) // redraw without the ghost
    return true
  }

  return [plugin, Prec.highest(keymap.of([{ key: 'Tab', run: accept }, { key: 'Escape', run: dismiss }]))]
}
