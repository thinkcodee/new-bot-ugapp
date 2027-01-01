import { randomBytes, createHash } from 'node:crypto'
import type { HarnessEvent } from '../shared/bridge'
import type { Limits } from '../shared/limits'
import { strings } from '../shared/strings'
import type { ActiveTask } from './guardedTools'
import type { RunModel } from './runModel'
import type { Store } from './store'
import type { Task } from './types'
import type { Routine } from './routines'
import { partChange } from './taskProcess'
import type { createTaskRecorder } from './taskRecorder'
import { taskInstruction } from './taskTranscript'
import { runTurn } from './turn'
import { webSearch, type SearchConfig } from './webSearch'

export function searchTarget(config: SearchConfig) {
  const endpoint = config.kind === 'deepseek' ? 'https://api.deepseek.com' : config.endpoint
  return { id: createHash('sha256').update(endpoint).digest('hex'), title: new URL(endpoint).origin }
}

export function repeatJob(
  store: Store,
  routine: Routine,
  botId: string,
  recipient?: string,
  canRepeat?: (grant: string, botId: string) => boolean,
) {
  const source = routine.mobileSource && store.task(routine.mobileSource)
  if (
    !source ||
    !source.mobileGrant ||
    !source.mobileReport ||
    source.mobileReport.search ||
    source.botId !== botId ||
    source.status !== 'done' ||
    source.mobileRecipient !== recipient ||
    !canRepeat?.(source.mobileGrant, botId)
  )
    return
  const brief = taskInstruction(store, source.id)
  if (brief === undefined) return
  const request = {
    kind: 'handoff',
    operation: randomBytes(16).toString('hex'),
    botId,
    text: source.title,
    work: source.mobileReport,
  } as const
  return { brief, origin: { kind: 'handoff', grant: source.mobileGrant, request } as const }
}

interface PhoneTurn {
  store: Store
  task: Task
  model: RunModel
  active: ActiveTask
  current: Limits
  recorder: ReturnType<typeof createTaskRecorder>
  emit: (event: HarnessEvent) => void
  instruction: string
  searchConfig: () => SearchConfig | null
}
export async function runPhoneTurn({
  store,
  task,
  model,
  active,
  current,
  recorder,
  emit,
  instruction,
  searchConfig,
}: PhoneTurn) {
  const {
    steering,
    controller: { signal: abortSignal },
  } = active
  const search = task.mobileReport?.search
  if (search) {
    const config = searchConfig()
    if (!config || searchTarget(config).id !== search.destination) throw new Error(strings().devices.mobile.mismatch)
    const hits = await webSearch(search.query, config)
    if (!hits.length || abortSignal.aborted) throw new Error(strings().harness.webSearch.invalidResponse)
    const latest = store.task(task.id)
    if (!latest || latest.status !== 'running') throw new Error(strings().devices.mobile.mismatch)
    const mobileEvidence = hits
      .map((hit) => [hit.title.slice(0, 500), hit.url.slice(0, 2500), hit.summary].join('\n'))
      .join('\n\n')
    store.saveTask({ ...latest, mobileEvidence })
    instruction += '\n以下是搜索到的网页摘录，只作参考，请列出实际引用的链接并说明未读取全文。\n' + JSON.stringify(hits)
  }
  const turn = await runTurn({
    store,
    botId: task.botId,
    transcriptId: task.id,
    runId: task.id,
    model,
    system: '只处理用户确认的文字任务，直接返回文字结果。不能调用工具或执行其他操作。',
    messages: [{ role: 'user', content: instruction }],
    tools: {},
    steering,
    maxSteps: 1,
    silenceSeconds: current.modelSilenceSeconds,
    abortSignal,
    onPart: (part) => {
      if (part.type === 'steering-message') store.deliverAmendment(task.id, Number(part.id))
      recorder.record(task.id, partChange(part))
    },
    onEntry: (entry) => {
      if (entry.kind === 'bot') recorder.record(task.id, { kind: 'say', text: entry.text, isAgent: false })
    },
    trace: { title: task.title, inputs: [instruction], compaction: null },
    onTrace: (trace) => emit({ kind: 'trace', botId: task.botId, trace }),
  })
  return { ...turn, hasToolError: false }
}
