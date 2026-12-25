import { useLayoutEffect, useRef, useState } from 'react'
import { defaultKeymap, history, historyKeymap } from '@codemirror/commands'
import { Compartment, EditorState, type Extension } from '@codemirror/state'
import { EditorView, keymap, placeholder } from '@codemirror/view'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import type { ComposerInputProps } from '@sgym/chat'
import { mentionBadges, mentionIndex, type MentionExercise } from './coach-mention-badges'
import './coach-exercise-composer.css'

export function CoachExerciseComposer(props: ComposerInputProps) {
  const { value, inputRef, visible } = props
  const catalog = useQuery(anyApi.exercises.listAllExercisesWithCategoriesAndActivations, visible ? {} : 'skip') as MentionExercise[] | undefined
  const me = useQuery(anyApi.users.me, visible ? {} : 'skip') as { gender?: string } | null | undefined
  const anatomy = me?.gender === 'female' ? 'female' : 'male'
  const [badgeConfig] = useState(() => new Compartment())
  const parent = useRef<HTMLDivElement>(null)
  const editor = useRef<{ view: EditorView; extensions: Extension; badges: Extension } | null>(null)
  const latest = useRef(props)

  useLayoutEffect(() => {
    latest.current = props
  }, [props])

  useLayoutEffect(() => {
    const extensions = [
      EditorView.lineWrapping,
      EditorView.contentAttributes.of({
        'data-slot': 'input-group-control',
        'aria-label': 'Message',
        inputmode: 'text',
        enterkeyhint: 'send',
        autocapitalize: 'sentences',
        spellcheck: 'true',
      }),
      placeholder('Ask SGym…'),
      history(),
      EditorView.updateListener.of(update => {
        if (update.docChanged) latest.current.onChange(update.state.doc.toString())
      }),
      EditorView.domEventHandlers({
        keydown(event, view) {
          if (event.key !== 'Enter' || event.shiftKey || event.isComposing || view.composing) return false
          latest.current.onSend(view.state.doc.toString())
          return true
        },
        paste(event) {
          return event.clipboardData ? latest.current.onPaste(event.clipboardData) : false
        },
      }),
      keymap.of([...historyKeymap, ...defaultKeymap]),
    ]
    const view = new EditorView({
      parent: parent.current!,
      doc: latest.current.value,
      extensions: [extensions, badgeConfig.of([])],
    })
    editor.current = { view, extensions, badges: [] }
    inputRef(view.contentDOM)
    if (latest.current.visible && !window.matchMedia('(pointer: coarse)').matches) view.focus()
    return () => {
      inputRef(null)
      editor.current = null
      view.destroy()
    }
  }, [badgeConfig, inputRef])

  useLayoutEffect(() => {
    const current = editor.current
    if (!current) return
    current.badges = visible ? mentionBadges(mentionIndex(catalog, anatomy)) : []
    current.view.dispatch({ effects: badgeConfig.reconfigure(current.badges) })
  }, [anatomy, badgeConfig, catalog, visible])

  useLayoutEffect(() => {
    const current = editor.current
    if (current && current.view.state.doc.toString() !== value) {
      // A send or thread switch replaces the draft and resets its undo history.
      current.view.setState(EditorState.create({ doc: value, extensions: [current.extensions, badgeConfig.of(current.badges)] }))
    }
  }, [badgeConfig, value])

  return <div ref={parent} className="coach-exercise-composer min-h-16 w-full text-base md:text-sm" />
}
