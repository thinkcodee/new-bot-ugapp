import { DatabaseSync } from 'node:sqlite'
import { Entry } from '../shared/bridge'
import { askOf } from '../shared/decisions'
import { checkVersion } from './migrations'
import { parseRows } from './parseRows'
import { trustBlocks } from './trustBlocks'

const TASK_OFFER_DATABASE_VERSION = 18

export function resetImportedApprovals(file: string, at: number) {
  const db = new DatabaseSync(file)
  try {
    if (!db.prepare("select 1 from sqlite_schema where type = 'table' and name = 'collaborations'").get()) return
    db.exec('begin')
    db.prepare(
      `update collaborations
       set data = json_set(json_remove(data, '$.nextCheckAt', '$.problem'),
                           '$.status', 'pending', '$.isRestored', json('true'), '$.updatedAt', ?)
       where kind = 'follow-up' and status = 'waiting'`,
    ).run(at)
    if (checkVersion(db) >= TASK_OFFER_DATABASE_VERSION) expireTaskOffers(db, at)
    db.exec('commit')
  } finally {
    db.close()
  }
}

function expireTaskOffers(db: DatabaseSync, at: number) {
  const decisions = db.prepare(
    `select transcript_id, data from entries indexed by decision_inputs
     where decision_input = 1 and case when json_valid(data) then
       json_type(data, '$.output.task') = 'object' or json_type(data, '$.taskDecision') = 'object' end
     order by transcript_id, seq`,
  )
  const open = new Map<string, { botId: string; ask: number; offer: string }>()
  for (const row of decisions.iterate()) {
    const [entry] = parseRows(Entry, [row])
    if (!entry) continue
    const botId = String(row.transcript_id)
    if (entry.kind === 'ask-ignored') {
      open.delete(`${botId}/${entry.ask}`)
      continue
    }
    const ask = askOf(entry)
    if (ask?.kind === 'question' && ask.question.task)
      open.set(`${botId}/${entry.seq}`, { botId, ask: entry.seq, offer: ask.question.task.offer })
  }

  const levels = db.prepare("select 1 from sqlite_schema where type = 'table' and name = 'trust_blocks'").get()
    ? trustBlocks(db)
    : undefined
  const next = db.prepare('select coalesce(max(seq), 0) + 1 as seq from entries where transcript_id = ?')
  const insert = db.prepare('insert into entries (transcript_id, seq, data) values (?, ?, ?)')
  for (const { botId, ask, offer } of open.values()) {
    const seq = Number(next.get(botId)?.seq)
    const taskDecision = { offer, isAccepted: false, isExpired: true as const }
    const entry: Entry = { kind: 'ask-ignored', ask, seq, at, isAutomatic: true, taskDecision }
    insert.run(botId, seq, JSON.stringify(entry))
    levels?.appended(botId, seq)
  }
}
