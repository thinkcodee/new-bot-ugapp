import { useSyncExternalStore } from 'react'
import type { Entry, Quote } from '../../shared/bridge'
import { askOf, type Decision } from '../../shared/decisions'
import { decisionKey } from '../decisionKey'

/** What is written to one bot and not sent yet; each bot keeps its own while another is open or the chat is closed. */
interface DraftContent {
  text: string
  examples?: string[]
  files: File[]
  quote: Quote | null
}

interface Draft extends DraftContent {
  saved: DraftContent[]
  fills: number // how often a text was put in the box from outside it: the box starts over with each
}

export type DraftChange = (current: Draft) => Partial<Draft>

export type Drafts = ReturnType<typeof createDrafts>

const EMPTY_DRAFT: Draft = { text: '', files: [], quote: null, fills: 0, saved: [] }

/**
 * Every bot's draft, kept above the chat so that closing the chat keeps it; outside React
 * state, and typed text tells no one: the box shows it already, and the chat reads it only when it puts a box up, so a
 * keystroke renders nothing around the box.
 */
export function createDrafts() {
  let drafts: Record<string, Draft> = {}
  const listeners = new Set<() => void>()
  const answers = new Map<string, DraftContent>()
  const store = {
    answer(botId: string, { seq, ask }: Decision) {
      const key = decisionKey(botId, seq)
      const quote = ask.kind === 'question' && { seq, text: ask.question.question }
      return {
        text: answers.get(key)?.text ?? '',
        onChange(text: string) {
          if (text && quote) answers.set(key, { text, files: [], quote })
          else answers.delete(key)
        },
      }
    },
    recorded(botId: string, entry: Entry) {
      if (!answers.size) return
      if (entry.kind === 'user' && entry.quote) answers.delete(decisionKey(botId, entry.quote.seq))
      if (entry.kind === 'ask-ignored') {
        if (entry.isAutomatic) keepAnswer(botId, entry.ask)
        else answers.delete(decisionKey(botId, entry.ask))
      }
      if (entry.kind === 'tool' && entry.name === 'ask_user') {
        const ask = askOf(entry)
        if (ask?.kind === 'question') {
          for (const seq of ask.question.replaces ?? []) if (seq < entry.seq) keepAnswer(botId, seq)
        }
      }
    },
    dropAnswers(botId: string, seqs: number[]) {
      for (const seq of seqs) answers.delete(decisionKey(botId, seq))
    },
    of: (botId: string) => drafts[botId] ?? EMPTY_DRAFT,
    edit(botId: string, change: DraftChange) {
      const current = drafts[botId] ?? EMPTY_DRAFT
      const next = { ...current, ...change(current) }
      drafts = { ...drafts, [botId]: next }
      if (
        next.files === current.files &&
        next.quote === current.quote &&
        next.saved === current.saved &&
        next.fills === current.fills &&
        next.examples === current.examples
      )
        return
      for (const listener of listeners) listener()
    },
    subscribe(listener: () => void) {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
  }
  return store

  function keepAnswer(botId: string, seq: number) {
    const key = decisionKey(botId, seq)
    const reply = answers.get(key)
    answers.delete(key)
    if (reply?.text.trim()) store.edit(botId, ({ saved }) => ({ saved: [reply, ...saved] }))
  }
}

export function useDraft(drafts: Drafts, botId: string): Draft {
  return useSyncExternalStore(drafts.subscribe, () => drafts.of(botId))
}

const hasContent = (draft: DraftContent) => Boolean(draft.text || draft.files.length || draft.quote || draft.examples)

export const recoverReply =
  (reply: DraftContent): DraftChange =>
  (current) =>
    hasContent(current) ? { saved: [reply, ...current.saved] } : { ...reply, fills: current.fills + 1 }

export const switchDraft: DraftChange = ({ saved, fills, ...current }) => {
  const [next, ...others] = saved
  if (!next) return {}
  if (hasContent(current)) others.push(current)
  return { examples: undefined, ...next, saved: others, fills: fills + 1 }
}

export const dropQuotes =
  (seqs: number[]): DraftChange =>
  ({ quote, saved }) => {
    const removed = (value: Quote | null) => value && seqs.includes(value.seq)
    return {
      quote: removed(quote) ? null : quote,
      saved: saved.some((item) => removed(item.quote))
        ? saved.map((item) => (removed(item.quote) ? { ...item, quote: null } : item)).filter(hasContent)
        : saved,
    }
  }

/** Puts a text in the message box for the user to finish and send, in place of what was typed. */
export const fillWith =
  (text: string): DraftChange =>
  ({ fills }) => ({ text, examples: undefined, fills: fills + 1 })

/** A panel shortcut can suggest what to say without replacing an unfinished message. */
export const suggest =
  (examples: string[]): DraftChange =>
  ({ text, fills }) => ({ text: text || examples[0], examples, fills: fills + 1 })
