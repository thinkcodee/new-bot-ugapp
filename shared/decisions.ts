import { z } from 'zod'
import type { Entry } from './bridge'
import { readableReply } from './replyChartText'
import { DutyOffer } from './duty'
import { isSkillOfferFresh, SkillOffer } from './skill'
import { strings } from './strings'
import { TaskEvidence } from './taskEvidence'

export const MAX_ANSWERS = 4
export const ReplacedQuestions = z.array(z.number().int().positive())

const TASK_OFFER_TTL_MS = 30 * 60_000

export function isTaskOfferFresh(at: number, now: number) {
  return now >= at && now - at < TASK_OFFER_TTL_MS
}

export const TaskOffer = z.object({
  title: z.string().trim().min(1).max(40),
  brief: z.string().trim().min(1).max(4000),
  botId: z.string().trim().min(1),
  sourceSeq: z.number().int().positive(),
  preflightId: z.string().min(1).optional(),
  offer: z.string().min(1),
  flowId: z.string().min(1).optional(),
  flowUpdatedAt: z.number().optional(),
  evidence: TaskEvidence.optional(),
})
export type TaskOffer = z.infer<typeof TaskOffer>

/** What ask_user records: a question the bot put to the user, and the answers it offers to pick from. */
const Question = z.object({
  question: z.string(),
  answers: z.array(z.string()).min(1).max(MAX_ANSWERS),
  replaces: ReplacedQuestions.optional(),
  task: TaskOffer.optional(),
})
type Question = z.infer<typeof Question>

/** What a bot puts to the user in its chat and then waits on: a duty card, an install card or a question. */
export type Ask =
  | { kind: 'duty'; offer: DutyOffer }
  | { kind: 'skill'; offer: SkillOffer }
  | { kind: 'question'; question: Question }

/** The ask a tool record holds; undefined for any other entry. */
export function askOf(entry: Entry): Ask | undefined {
  return entry.kind === 'tool' ? askFromTool(entry.name, entry.output) : undefined
}

export function askFromTool(name: string, output: unknown): Ask | undefined {
  switch (name) {
    case 'propose_duty': {
      const offer = DutyOffer.safeParse(output).data
      return offer && { kind: 'duty', offer }
    }
    case 'install_skill': {
      const offer = SkillOffer.safeParse(output).data
      return offer && { kind: 'skill', offer }
    }
    case 'ask_user': {
      const question = Question.safeParse(output).data
      return question && { kind: 'question', question }
    }
    default:
      return undefined
  }
}

/** What a reply to an entry quotes: a message's own text, or the question a bot asked; undefined when it has neither. */
export function quotedText(entry: Entry, pending: Decision[]): string | undefined {
  if (entry.kind === 'bot') return readableReply(entry.text)
  const ask = askOf(entry)
  if (ask?.kind !== 'question') return 'text' in entry ? entry.text : undefined
  if (ask.question.task || !pending.some(({ seq }) => seq === entry.seq))
    throw new Error(strings().harness.askNotWaiting)
  return ask.question.question
}

/** An ask still waiting on the user, with the entry that holds it. */
export interface Decision {
  seq: number
  at: number
  ask: Ask
}

export function matchingQuestions(pending: Decision[], text: string) {
  const answer = text.trim()
  return pending.filter(
    ({ ask }) => ask.kind === 'question' && !ask.question.task && ask.question.answers.includes(answer),
  )
}

/** A typed option settles one question, recorded as the same quote as clicking it. */
export function questionForAnswer(pending: Decision[], text: string): number | null {
  const matches = matchingQuestions(pending, text)
  return matches.length === 1 ? matches[0].seq : null
}

/** A duty can be agreed from its own chat or the main bot's. */
export function checkDutyVersion(entry: Entry, versionOf: (botId: string) => number | undefined): Entry {
  if (entry.kind !== 'tool' || entry.name !== 'propose_duty' || entry.isOutdated) return entry
  const offer = DutyOffer.safeParse(entry.output).data
  if (!offer || (versionOf(offer.botId) ?? 0) <= offer.baseVersion) return entry
  return { ...entry, isOutdated: true }
}

/** The asks of one chat still waiting on the user, oldest first. Entries may come in any order. */
export function pendingDecisions(entries: Entry[], now: number): Decision[] {
  const { asks, status } = decisionsIn(entries, now)
  return asks.filter((decision) => status(decision) === 'pending').sort((a, b) => a.seq - b.seq)
}

export function restorableQuestions(entries: Entry[], now: number) {
  const ignored = new Set(entries.flatMap((entry) => (entry.kind === 'ask-ignored' ? [entry.ask] : [])))
  if (!ignored.size) return []
  const visible = entries.filter((entry) => entry.kind !== 'ask-ignored')
  return pendingDecisions(visible, now).filter(
    ({ ask, seq }) => ask.kind === 'question' && !ask.question.task && ignored.has(seq),
  )
}

export function chatOffer(entries: Entry[], offerId: string, now: number) {
  const { asks, status } = decisionsIn(entries, now)
  const card = asks.find(({ ask }) => ask.kind !== 'question' && ask.offer.offer === offerId)
  return card && { ask: card.ask, status: status(card) }
}

export function decisionsIn(entries: Entry[], now: number) {
  const answered = new Set<string>()
  const ignored = new Set<number>()
  const closed = new Map<number, Extract<Entry, { kind: 'ask-ignored' }>['taskDecision']>()
  const replied = new Set<number>()
  const replaced = new Set<number>()
  const latestDutyCard = new Map<string, number>()
  const asks: Decision[] = []
  const outdated = new Set<number>()
  let lastLegacyReply = 0
  for (const entry of entries) {
    switch (entry.kind) {
      case 'duty-answer':
      case 'skill-answer':
        answered.add(entry.offer)
        break
      case 'ask-ignored':
        if (entry.ask >= entry.seq) break
        if (entry.isAutomatic) closed.set(entry.ask, entry.taskDecision)
        else ignored.add(entry.ask)
        break
      case 'user':
        if (entry.quote) replied.add(entry.quote.seq)
        else if (entry.isLegacyReply) lastLegacyReply = Math.max(lastLegacyReply, entry.seq)
        break
      case 'tool': {
        const ask = askOf(entry)
        if (!ask) break
        asks.push({ seq: entry.seq, at: entry.at, ask })
        if (ask.kind === 'question') {
          for (const seq of ask.question.replaces ?? []) if (seq < entry.seq) replaced.add(seq)
        }
        if (ask.kind === 'duty') {
          if (entry.isOutdated) outdated.add(entry.seq)
          const { botId } = ask.offer
          latestDutyCard.set(botId, Math.max(latestDutyCard.get(botId) ?? 0, entry.seq))
        }
        break
      }
    }
  }

  function status({ seq, at, ask }: Decision) {
    if (ignored.has(seq)) return 'ignored'
    if (ask.kind !== 'question' && answered.has(ask.offer.offer)) return 'answered'
    switch (ask.kind) {
      case 'duty':
        if (outdated.has(seq)) return 'outdated'
        return latestDutyCard.get(ask.offer.botId) === seq ? 'pending' : 'replaced'
      case 'skill':
        return isSkillOfferFresh(at, now) ? 'pending' : 'expired'
      case 'question':
        if (!ask.question.task && (seq <= lastLegacyReply || replied.has(seq))) return 'answered'
        if (replaced.has(seq)) return 'replaced'
        if (closed.has(seq)) return 'closed'
        return ask.question.task && !isTaskOfferFresh(at, now) ? 'expired' : 'pending'
      default:
        return ask satisfies never
    }
  }
  return { asks, status, taskDecision: (seq: number) => closed.get(seq) }
}
