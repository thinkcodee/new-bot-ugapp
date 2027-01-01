import type { ModelMessage } from 'ai'
import { transcriptRange } from './context'
import type { Store } from './store'
import { clip } from './textWindow'
import { toMessages } from './transcriptText'
import type { EntryInput, HarnessState } from './types'
import type { Workspace } from './workspace'

const MAX_CHARS = 4_000_000
const MAX_MESSAGES = 32_000
const MAX_TRANSCRIPTS = 2
const QUOTE_CHARS = 200 // enough to tell which message it is; its ref opens the rest

interface DebugTranscript {
  revision: string
  bots: HarnessState['bots']
  messages: ModelMessage[]
  transcript: ReturnType<typeof transcriptRange>
}

export function createChatTranscript(store: Store) {
  const recent = new Map<string, DebugTranscript>()

  function withoutDeletedQuote<T extends EntryInput>(botId: string, input: T): T {
    if (input.kind !== 'user' || !input.quote || !store.wasDeleted(botId, input.quote.seq)) return input
    return { ...input, quote: undefined }
  }

  function read(botId: string, images: Workspace | null, isDebug: boolean) {
    const state = store.get()
    const revision = isDebug && !images ? store.transcriptRevision(botId) : null
    const previous = recent.get(botId)
    recent.delete(botId)
    if (previous && previous.revision === revision && previous.bots === state.bots) {
      recent.set(botId, previous)
      return previous
    }
    const entries = store
      .range(botId, state.bots[botId].summarizedUpTo + 1)
      .map((entry) => withoutDeletedQuote(botId, entry))
    const messages = toMessages(botId, entries, state, images)
    const transcript = transcriptRange(entries)
    if (revision && fits(messages)) {
      const oldest = recent.keys().next().value
      if (recent.size >= MAX_TRANSCRIPTS && oldest !== undefined) recent.delete(oldest)
      recent.set(botId, { revision, bots: state.bots, messages, transcript })
    }
    return { messages, transcript }
  }

  return { read, withoutDeletedQuote, clear: () => recent.clear() }
}

export function quotePreview(seq: number, text: string) {
  return { seq, text: clip(text, QUOTE_CHARS) }
}

function fits(messages: ModelMessage[]) {
  if (messages.length > MAX_MESSAGES) return false
  let chars = 0
  for (const { content } of messages) {
    if (typeof content !== 'string') return false
    chars += content.length
    if (chars > MAX_CHARS) return false
  }
  return true
}
