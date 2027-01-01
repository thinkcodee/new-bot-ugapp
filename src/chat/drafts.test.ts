import { expect, it, vi } from 'vitest'
import type { Decision } from '../../shared/decisions'
import { createDrafts, dropQuotes, fillWith, recoverReply, switchDraft } from './drafts'

const question: Decision = {
  seq: 1,
  at: 1,
  ask: { kind: 'question', question: { question: '今天发吗？', answers: ['发', '不发'] } },
}

it('keeps answers local to each bot without notifying the chat while typing', () => {
  const drafts = createDrafts()
  const listener = vi.fn()
  drafts.subscribe(listener)
  drafts.answer('chief', question).onChange('周五发')
  expect(drafts.answer('secretary', question).text).toBe('')
  expect(drafts.answer('chief', question).text).toBe('周五发')
  expect(listener).not.toHaveBeenCalled()
})

it('clears a card draft when the reply quoting that question is recorded', () => {
  const drafts = createDrafts()
  drafts.answer('chief', question).onChange('周五发')
  drafts.recorded('chief', { kind: 'user', seq: 2, at: 2, text: '还有一件事' })
  expect(drafts.answer('chief', question).text).toBe('周五发')
  drafts.recorded('chief', { kind: 'user', seq: 3, at: 3, text: '发', quote: { seq: 1, text: '今天发吗？' } })
  expect(drafts.answer('chief', question).text).toBe('')
})

it('drops only the answer for the question deleted in this chat', () => {
  const drafts = createDrafts()
  drafts.answer('chief', question).onChange('周五发')
  drafts.answer('secretary', question).onChange('明天发')
  drafts.dropAnswers('chief', [1])
  expect(drafts.answer('chief', question).text).toBe('')
  expect(drafts.answer('secretary', question).text).toBe('明天发')
})

it('keeps a draft with the original quote when a question closes automatically', () => {
  const drafts = createDrafts()
  drafts.answer('chief', question).onChange('周五发')
  drafts.recorded('chief', { kind: 'ask-ignored', seq: 2, at: 2, ask: 1, isAutomatic: true })
  expect(drafts.answer('chief', question).text).toBe('')
  expect(drafts.of('chief').saved).toEqual([{ text: '周五发', quote: { seq: 1, text: '今天发吗？' }, files: [] }])
})

it("keeps each bot's draft apart and tells subscribers when one changes", () => {
  const drafts = createDrafts()
  const listener = vi.fn()
  drafts.subscribe(listener)
  drafts.edit('chief', () => ({ quote: { seq: 3, text: '那条' } }))
  expect(drafts.of('chief').quote).toEqual({ seq: 3, text: '那条' })
  expect(drafts.of('secretary').quote).toBeNull()
  expect(listener).toHaveBeenCalledTimes(1)
})

it('keeps what is typed without telling subscribers, so a keystroke does not re-render the chat', () => {
  const drafts = createDrafts()
  const listener = vi.fn()
  drafts.subscribe(listener)
  drafts.edit('chief', () => ({ text: '写到一半' }))
  expect(drafts.of('chief').text).toBe('写到一半')
  expect(listener).not.toHaveBeenCalled()
  drafts.edit('chief', fillWith('换一句'))
  expect(listener).toHaveBeenCalledTimes(1)
})

it('starts the box over each time a text is filled in from outside it', () => {
  const drafts = createDrafts()
  drafts.edit('chief', fillWith('第一句'))
  drafts.edit('chief', fillWith('第二句'))
  expect(drafts.of('chief')).toMatchObject({ text: '第二句', fills: 2 })
})

it('drops an empty alternate draft when its only quote is deleted', () => {
  const drafts = createDrafts()
  drafts.edit('chief', () => ({ quote: { seq: 1, text: '原话' } }))
  drafts.edit('chief', recoverReply({ text: '未发送', files: [], quote: { seq: 2, text: '问题' } }))
  drafts.edit('chief', switchDraft)
  drafts.edit('chief', dropQuotes([1]))
  expect(drafts.of('chief')).toMatchObject({ text: '未发送', saved: [], quote: { seq: 2 } })
})
