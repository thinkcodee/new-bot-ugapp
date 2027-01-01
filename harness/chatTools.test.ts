// @vitest-environment node
import { expect, it, vi } from 'vitest'
import { DEFAULT_LIMITS } from '../shared/limits'
import { trustOf } from '../shared/trust'
import { chatTools } from './chatTools'
import { applyFlowChange } from './flowChange'
import { createStore } from './store'

const RELEASE = { id: 'f1', name: '发版', when: '发版时', steps: ['发布'], notes: [] }
const OPTIONS = { toolCallId: 'call', messages: [], context: {} }

function setup() {
  const store = createStore(':memory:')
  store.syncRoster([
    { id: 'chief', name: '总管' },
    { id: 'publisher', name: '发版专员' },
  ])
  const before = { ...RELEASE, updatedAt: 1 }
  store.updateBot('publisher', { flows: [before] })
  const tools = chatTools({
    botId: 'publisher',
    store,
    emit: vi.fn(),
    limits: DEFAULT_LIMITS,
    models: { accounts: vi.fn(), listModels: vi.fn(), modelOf: vi.fn() },
    tasks: {
      start: vi.fn(),
      stop: vi.fn(),
      amend: vi.fn(),
      startRoutine: vi.fn(),
      checkFollowUps: vi.fn(),
      stopAll: vi.fn(),
      stopDeleted: vi.fn(),
      startWaiting: vi.fn(),
      process: vi.fn(),
    },
    isCurrent: () => true,
    delegated: [],
    inputs: [],
    pending: [],
  })
  return { store, tools, before }
}

it.each(['save_flow', 'delete_flow'] as const)(
  'blocks a stale %s after the user approved another bot’s change',
  async (name) => {
    const { store, tools, before } = setup()
    const saved = store.transaction(() =>
      applyFlowChange(store, {
        id: 'c1',
        from: 'chief',
        to: 'publisher',
        sourceSeq: 1,
        createdAt: 2,
        updatedAt: 2,
        kind: 'flow-change',
        status: 'pending',
        request: '发布后清理 worktree',
        flowName: before.name,
        before,
        after: { ...before, steps: [...before.steps, '清理 worktree'] },
      }),
    )
    await expect(tools[name].execute?.(RELEASE, OPTIONS)).rejects.toThrow('流程有了新版本')
    expect(store.readBotFlows('publisher')).toEqual(saved)
    store.close()
  },
)

it('allows multiple edits of the same flow in a single turn', async () => {
  const { store, tools } = setup()
  await tools.save_flow.execute?.({ ...RELEASE, steps: ['发布', '核对'] }, OPTIONS)
  await tools.save_flow.execute?.({ ...RELEASE, steps: ['发布', '核对', '汇报'] }, OPTIONS)
  expect(store.readBotFlows('publisher')[0].steps).toEqual(['发布', '核对', '汇报'])
  store.close()
})

it('ranks the roster from the same visible scoring entries as the island, without loading entire transcripts', async () => {
  const { store, tools } = setup()
  const saved = { saved: 'f1', isNew: true, mention: 'report' }
  const result = { kind: 'task-result', taskId: 't1', title: 'report', text: 'done', status: 'done' } as const
  for (let index = 0; index < 5; index++) store.append('chief', { kind: 'user', text: 'question' })
  store.deleteMessages('chief', [1])
  store.append('publisher', { kind: 'tool', name: 'save_flow', output: saved })
  store.append('publisher', { kind: 'tool', name: 'save_flow', output: { ...saved, isNew: false } })
  store.append('publisher', { kind: 'tool', name: 'read_file', output: 'x'.repeat(16_000) })
  store.append('publisher', result)
  store.append('publisher', { ...result, flowId: 'f1' })
  store.append('publisher', { ...result, flowId: 'f1', taskId: 't2' })
  store.append('publisher', { ...result, flowId: 'f2', taskId: 't3', status: 'failed' })
  const expected = ['publisher', 'chief'].map((id) => trustOf(store.range(id, 1)))
  const readAll = vi.spyOn(store, 'range')
  expect(await tools.list_bot_levels.execute?.({}, OPTIONS)).toMatchObject(expected)
  expect(readAll).not.toHaveBeenCalled()
  store.close()
})
