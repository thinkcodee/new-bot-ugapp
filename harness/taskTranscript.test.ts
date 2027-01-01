// @vitest-environment node
import { expect, it, vi } from 'vitest'
import { createStore } from './store'
import { taskConclusionText, taskInstruction } from './taskTranscript'

it('reads only sequence one and preserves an empty instruction', () => {
  const store = createStore(':memory:')
  store.append('t1', { kind: 'from-bot', from: 'chief', text: '' })
  store.append('t1', { kind: 'bot', text: 'Progress' })
  const range = vi.spyOn(store, 'range')
  expect(taskInstruction(store, 't1')).toBe('')
  expect(range).toHaveBeenCalledExactlyOnceWith('t1', 1, 1)
  store.close()
})

it('does not substitute a later delegation for a missing instruction', () => {
  const store = createStore(':memory:')
  expect(taskInstruction(store, 't1')).toBeUndefined()
  store.append('t1', { kind: 'user', text: 'Question' })
  store.append('t1', { kind: 'from-bot', from: 'chief', text: 'Another request' })
  expect(taskInstruction(store, 't1')).toBeUndefined()
  store.close()
})

it('distinguishes an empty final reply from a missing conclusion', () => {
  const store = createStore(':memory:')
  const task = {
    id: 't1',
    botId: 'secretary',
    requestedBy: 'chief',
    source: { kind: 'chat' },
    title: 'Review',
    status: 'done',
    statusText: '',
    createdAt: 1,
  } as const
  expect(taskConclusionText(store, task)).toBeUndefined()
  store.append(task.id, { kind: 'bot', text: '' })
  expect(taskConclusionText(store, task)).toBe('')
  store.close()
})
