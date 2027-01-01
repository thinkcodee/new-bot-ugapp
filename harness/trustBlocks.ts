import type { DatabaseSync } from 'node:sqlite'
import { Entry } from '../shared/bridge'
import { trustFromCounts, trustOf, trustTally } from '../shared/trust'
import { parseRows } from './parseRows'

const BLOCK_SIZE = 128
const blockStart = (seq: number) => seq - ((seq - 1) % BLOCK_SIZE)

export function trustBlocks(db: DatabaseSync) {
  const inputs =
    db.prepare(`select case when json_type(data,'$.text') = 'text' then json_set(data,'$.text','') else data end as data
    from entries indexed by trust_inputs where transcript_id = ? and trust_input = 1 and seq >= ? and seq < ?
    and not exists (select 1 from deleted where deleted.transcript_id = entries.transcript_id and deleted.seq = entries.seq)
    order by seq`)
  const entries = (id: string, start: number, end: number) => parseRows(Entry, inputs.all(id, start, end))
  const save = db.prepare('insert or replace into trust_blocks values (?,?,?,?,?,?)')
  const counts = db.prepare(`select sum(messages) as messages, sum(saved) as saved, sum(runs) as runs
    from trust_blocks where transcript_id = ? and start < ?`)
  const completed = db.prepare(`select value from trust_blocks, json_each(completed)
    where transcript_id = ? and start < ? and runs > 0 order by start, key`)
  const latest = db.prepare('select max(seq) as seq from entries where transcript_id = ?')
  const remove = db.prepare('delete from trust_blocks where transcript_id = ?')

  function summarize(id: string, start: number) {
    const rows = entries(id, start, start + BLOCK_SIZE)
    const tally = trustTally(rows, rows.length)
    save.run(id, start, tally.messages, tally.flowsSaved, tally.flowRuns, JSON.stringify([...tally.completed]))
  }
  function before(id: string, seq: number) {
    const start = blockStart(seq)
    const sums = counts.get(id, start)
    const runs = Number(sums?.runs ?? 0)
    const flows = new Set<string>()
    if (runs) for (const row of completed.iterate(id, start)) flows.add(String(row.value))
    const prior = trustFromCounts(Number(sums?.messages ?? 0), Number(sums?.saved ?? 0), runs, flows)
    const rows = entries(id, start, seq)
    return trustTally(rows, rows.length, prior)
  }
  return {
    before,
    trust: (id: string) => trustOf([], before(id, Number(latest.get(id)?.seq ?? 0) + 1)),
    forget: (id: string) => remove.run(id),
    appended(id: string, seq: number) {
      if (seq % BLOCK_SIZE === 0) summarize(id, blockStart(seq))
    },
    deleted(id: string, seqs: number[]) {
      for (const start of new Set(seqs.map(blockStart))) summarize(id, start)
    },
    rebuild() {
      const blocks = db.prepare(`select distinct transcript_id, (seq - 1) / ${BLOCK_SIZE} as block
        from entries indexed by trust_inputs where trust_input = 1`)
      for (const row of blocks.iterate()) summarize(String(row.transcript_id), Number(row.block) * BLOCK_SIZE + 1)
    },
  }
}
