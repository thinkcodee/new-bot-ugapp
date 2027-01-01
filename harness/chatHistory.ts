import type { DatabaseSync, StatementSync } from 'node:sqlite'
import { Entry, type HistoryPage } from '../shared/bridge'
import { askOf, checkDutyVersion, pendingDecisions } from '../shared/decisions'
import { taskCardOf, withTaskCard } from '../shared/taskCard'
import { trustBlocks } from './trustBlocks'
import { parseRows } from './parseRows'
import { withRoutineReport } from './routineReports'
import type { Task } from './types'

const PAGE_SIZE = 64
const MAX_PAGE_ROWS = 256
const WITHOUT_TEXT = "case when json_type(data,'$.text') = 'text' then json_set(data,'$.text','') else data end"

interface Options {
  notDeleted: string
  legacyThrough: (botId: string) => number
  dutyVersion: (botId: string) => number | undefined
  task: (taskId: string) => Task | undefined
  decisionEntries: (botId: string, before: number) => Entry[]
}

export function createChatHistory(db: DatabaseSync, options: Options) {
  // SQLite can evaluate json_extract ahead of json_valid in an AND. CASE also guards hand-edited rows.
  const query = `select seq, case when json_valid(data) then case when json_extract(data, '$.kind') = 'file-edit' then json_remove(data, '$.content') else data end else data end as data
    from entries where transcript_id = ? and ${options.notDeleted} and case when json_valid(data) then
      json_extract(data, '$.kind') <> 'tool' or json_extract(data, '$.name') in
        ('save_flow', 'install_skill', 'propose_duty', 'ask_user', 'start_task', 'stop_task', 'amend_task')
    end`
  const all = db.prepare(`${query} order by seq`)
  const earlier = db.prepare(`${query} and seq < ? order by seq desc limit ?`)

  const replies = db.prepare(
    `select case when json_valid(data) then ${WITHOUT_TEXT} end as data from entries where transcript_id = :botId and seq = (
      select seq from chat_text where transcript_id = :botId and seq < :before and kind = 'bot' order by seq desc limit 1
    )`,
  )

  const levels = trustBlocks(db)
  return {
    appended: levels.appended,
    deleted: levels.deleted,
    trust: levels.trust,
    forget: levels.forget,
    history(botId: string) {
      return chatHistory(parseRows(Entry, all.all(botId)), botId, options)
    },
    historyPage(botId: string, before = Number.MAX_SAFE_INTEGER): HistoryPage {
      const { rows, beforeSeq } = pageRows(earlier, botId, before)
      const history = chatHistory(rows, botId, options)
      if (beforeSeq === undefined) return { entries: history }
      const entries = history.filter((entry) => entry.seq >= beforeSeq)
      const tally = levels.before(botId, beforeSeq)
      const decisions = options.decisionEntries(botId, beforeSeq)
      const pending = new Set(pendingDecisions(decisions, Date.now()).map((decision) => decision.seq))
      return {
        entries,
        prior: {
          beforeSeq,
          joinedAt: firstStamp(all, botId) ?? entries[0].at,
          lastFallback: lastFallback(replies, botId, beforeSeq),
          tally: { ...tally, completed: [...tally.completed] },
          decisions: decisions.filter((entry) => pending.has(entry.seq)),
        },
      }
    },
  }
}

function lastFallback(replies: StatementSync, botId: string, before: number) {
  const [last] = parseRows(Entry, replies.all({ botId, before }))
  if (last?.kind === 'bot' && last.fallbackFrom !== undefined)
    return { model: last.model, fallbackFrom: last.fallbackFrom }
}

function firstStamp(all: StatementSync, botId: string) {
  for (const row of all.iterate(botId)) {
    const [entry] = parseRows(Entry, [row])
    if (entry && withTaskCard(entry)) return entry.at
  }
}

function pageRows(earlier: StatementSync, botId: string, before: number) {
  let cursor = before
  const rows: Entry[] = []
  let visible = 0
  let count = 0
  while (!count || rows.length < count + 2) {
    const limit = count ? count + 2 - rows.length : PAGE_SIZE - visible + 2
    const batch = earlier.all(botId, cursor, limit)
    for (const row of batch) {
      cursor = Number(row.seq)
      const [entry] = parseRows(Entry, [row])
      if (!entry || entry.seq !== cursor) continue
      rows.push(entry)
      if (count) continue
      if (hasMessage(entry)) visible++
      if (visible === PAGE_SIZE || (visible > 0 && rows.length >= MAX_PAGE_ROWS)) count = rows.length
    }
    if (batch.length < limit) break
  }
  // Routine metadata depends on both preceding entries. Keep the result beside its reply if the pair straddles a page.
  if (count && rows[count - 1].kind === 'bot' && rows[count]?.kind === 'task-result') count++
  const beforeSeq = count && rows.length > count ? rows[count - 1].seq : undefined
  return { rows: rows.reverse(), beforeSeq }
}

function hasMessage(entry: Entry) {
  if (entry.kind === 'tool') return Boolean(askOf(entry) || taskCardOf(entry))
  return !['skill-answer', 'duty-answer', 'ask-ignored', 'file-edit'].includes(entry.kind)
}

function chatHistory(entries: Entry[], botId: string, options: Options): Entry[] {
  const legacyThrough = options.legacyThrough(botId)
  return entries.flatMap((entry, index): Entry | Entry[] => {
    if (entry.kind === 'bot') {
      const previous = entries[index - 2]
      if (previous?.kind === 'task-result' || previous?.kind === 'user') return entry
      return withRoutineReport(botId, entries[index - 1], entry, options.task)
    }
    if (entry.kind === 'user' && !entry.quote && entry.seq <= legacyThrough) return { ...entry, isLegacyReply: true }
    return withTaskCard(checkDutyVersion(entry, options.dutyVersion)) ?? []
  })
}
