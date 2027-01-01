// @vitest-environment node
import { expect, it } from 'vitest'
import { createStore } from '../../harness/store'
import { seed } from './seed'

it('populates every switch target with a distinct last reply and another page of mixed history', ({
  onTestFinished,
}) => {
  const store = createStore(':memory:')
  onTestFinished(store.close)
  const ids = seed(store, { bots: 5, entries: 1000 })
  expect(ids).toEqual(['chief', 'bot1', 'bot2', 'bot3', 'bot4'])
  expect(store.sidebar()?.pinned).toEqual(ids.slice(0, 2))
  for (const id of ids) {
    expect(store.range(id, 1)).toHaveLength(200)
    const { entries, prior } = store.historyPage(id)
    expect(prior).toBeDefined()
    expect(entries).toHaveLength(64)
    expect(entries.at(-1)).toMatchObject({ kind: 'bot', text: `End of chat ${id} done` })
    expect(entries.some((entry) => entry.kind === 'user' && entry.attachments?.length)).toBe(true)
    expect(entries.some((entry) => entry.kind === 'bot' && entry.text.length >= 420 && entry.text.includes('|'))).toBe(
      true,
    )
    const result = entries.find((entry) => entry.kind === 'task-result')
    expect(result && store.task(result.taskId)).toMatchObject({ botId: id, status: 'done' })
    expect(store.decisionCount(id)).toBe(1)
  }
  expect(store.pendingResults()).toEqual([])
  expect(store.unfinishedTasks()).toEqual([])
})

it('preserves the requested total even when the quieter chats divide unevenly', ({ onTestFinished }) => {
  const store = createStore(':memory:')
  onTestFinished(store.close)
  const ids = seed(store, { bots: 12, entries: 2401 })
  expect(store.get().roster).toEqual(ids)
  const counts = ids.map((id) => store.range(id, 1).length)
  expect(counts.slice(0, 5)).toEqual([400, 400, 400, 400, 400])
  expect(counts.reduce((total, count) => total + count, 0)).toBe(2401)
})

it('rejects an existing workspace before saving a sidebar', ({ onTestFinished }) => {
  const store = createStore(':memory:')
  onTestFinished(store.close)
  store.syncRoster([{ id: 'existing', name: 'Existing' }])
  expect(() => seed(store, { bots: 5, entries: 1000 })).toThrow(/empty/)
  expect(store.sidebar()).toBeNull()
  expect(store.get().roster).toEqual(['existing'])
})
