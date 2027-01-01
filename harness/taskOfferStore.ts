import type { DatabaseSync } from 'node:sqlite'
import { Entry } from '../shared/bridge'
import { TaskEvidence } from '../shared/taskEvidence'
import { parseRows } from './parseRows'
import { Task } from './types'

export function taskOfferStore(db: DatabaseSync) {
  const preflight = db.prepare(
    `select data from tasks indexed by pending_preflights
     where requested_by = ? and json_valid(data) and json_extract(data, '$.isFollowUpApprovalRequired') = 1
       and not exists (select 1 from deleted where transcript_id = tasks.requested_by
         and seq = json_extract(tasks.data, '$.preflightSeq'))
     order by created_at desc limit 1`,
  )
  const results = db.prepare(
    `select json_extract(data, '$.evidence.github') as data from tasks indexed by github_task_results
     where unfinished = 0 and json_valid(data) and json_extract(data, '$.evidence.github.repository') is not null
       and lower(json_extract(data, '$.evidence.github.repository')) = lower(?) and json_extract(data, '$.endedAt') >= ?`,
  )
  const decision = db.prepare(
    `select data from entries indexed by decision_inputs
     where transcript_id = ? and seq > ? and decision_input = 1 and case when json_valid(data) then
       json_extract(data, '$.kind') = 'ask-ignored' and json_extract(data, '$.ask') = ?
       and json_type(data, '$.taskDecision') = 'object' end limit 1`,
  )
  const newerUser = db.prepare(
    `select 1 from entries indexed by trust_inputs
     where transcript_id = ? and seq > ? and trust_input = 1
       and case when json_valid(data) then json_extract(data, '$.kind') = 'user' end limit 1`,
  )
  return {
    pendingPreflight: (botId: string) => parseRows(Task, preflight.all(botId)).at(0),
    githubTaskResults: (repository: string, since: number) =>
      parseRows(TaskEvidence.shape.github.unwrap(), results.all(repository, since)),
    taskDecision(botId: string, seq: number) {
      const [entry] = parseRows(Entry, decision.all(botId, seq, seq))
      return entry?.kind === 'ask-ignored' ? entry : undefined
    },
    hasNewerUser: (botId: string, seq: number) => Boolean(newerUser.get(botId, seq)),
  }
}
