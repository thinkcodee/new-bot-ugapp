import { useMemo, useState } from 'react'
import type { Entry } from '../shared/bridge'
import { isSkillOfferFresh } from '../shared/skill'
import { type Decision, isTaskOfferFresh, pendingDecisions } from '../shared/decisions'
import { decisionKey } from './decisionKey'
import type { SendKey } from './preferences'
import { useAutoDismiss } from './ui/useAutoDismiss'

const UNDO_MS = 4000

export interface AnswerDraft {
  text: string
  onChange: (text: string) => void
  sendKey: SendKey
}

/** The asks of the open chat still waiting on the user, the one the island shows opened, and what the user does with them. */
export interface Decisions {
  pending: Decision[] // oldest first
  shown: Decision | undefined // opened on the island; undefined while it rests
  ignored: Decision | undefined // the ask just ignored, while that can still be undone
  show: (seq: number | null) => void
  answerDraft: (decision: Decision) => AnswerDraft
  answer: (seq: number, answer: string) => boolean // a question: sent as the user's reply quoting it; false: refused
  ignore: (seq: number) => void
  undoIgnore: () => void
}

interface Options {
  botId: string
  entries: Entry[]
  answering: number[]
  answerDraft: Decisions['answerDraft']
  onReply: (text: string, quoteSeq: number) => boolean // false: refused, and the chat says why
  onIgnore: (seq: number, isIgnored: boolean) => Promise<boolean> // false: it failed, and the chat says why
}

/**
 * What waits on the user in one bot's chat. An ask answered or ignored here leaves at once, before the entry saying so
 * reaches the chat, and comes back if ignoring it fails; the island then shows the next one in line, or rests once none
 * is left.
 */
export function useDecisions({ botId, entries, answering, answerDraft, onReply, onIgnore }: Options): Decisions {
  const [opened, setOpened] = useState<{ botId: string; seq: number } | null>(null)
  const [hidden, setHidden] = useState<string[]>([]) // botId#seq of ignores awaiting confirmation
  const [ignoring, setIgnoring] = useState<{ id: number; botId: string; decision: Decision; text: string }>()
  useAutoDismiss(ignoring?.id, UNDO_MS, () => setIgnoring(undefined))
  const candidates = useMemo(() => pendingDecisions(entries, Date.now()), [entries])
  const now = Date.now()
  const pending = candidates.filter(
    ({ seq, at, ask }) =>
      !answering.includes(seq) &&
      !hidden.includes(decisionKey(botId, seq)) &&
      (ask.kind !== 'skill' || isSkillOfferFresh(at, now)) &&
      (ask.kind !== 'question' || !ask.question.task || isTaskOfferFresh(at, now)),
  )
  const shown = opened?.botId === botId ? pending.find(({ seq }) => seq === opened.seq) : undefined

  const advance = (seq: number) => {
    if (shown?.seq !== seq) return
    const next = nextAfter(pending, seq)
    setOpened(next ? { botId, seq: next.seq } : null)
  }

  return {
    pending,
    shown,
    answerDraft,
    ignored: ignoring?.botId === botId ? ignoring.decision : undefined,
    show: (seq) => setOpened(seq === null ? null : { botId, seq }),
    answer(seq, answer) {
      const isSent = onReply(answer, seq)
      if (isSent) advance(seq)
      return isSent
    },
    ignore(seq) {
      const decision = pending.find((candidate) => candidate.seq === seq)
      if (!decision) return
      const ref = decisionKey(botId, seq)
      setHidden((current) => [...current, ref])
      advance(seq)
      setIgnoring({ id: Date.now(), botId, decision, text: answerDraft(decision).text })
      void onIgnore(seq, true).then((isDone) => {
        setHidden((current) => current.filter((each) => each !== ref))
        if (!isDone) setIgnoring(undefined)
      })
    },
    undoIgnore() {
      if (ignoring?.botId !== botId) return
      const { seq } = ignoring.decision
      setIgnoring(undefined)
      void onIgnore(seq, false).then((isDone) => {
        if (!isDone) return
        if (ignoring.text) answerDraft(ignoring.decision).onChange(ignoring.text)
        setOpened((current) => (current === opened ? { botId, seq } : current))
      })
    },
  }
}

/** The ask that takes the place of the one at seq once it leaves: the one after it, or before it when it was the last. */
export function nextAfter(pending: Decision[], seq: number): Decision | undefined {
  const at = pending.findIndex((decision) => decision.seq === seq)
  const rest = pending.filter((decision) => decision.seq !== seq)
  return rest[Math.min(at, rest.length - 1)]
}
