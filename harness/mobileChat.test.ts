import { expect, it } from 'vitest'
import { strings } from '../shared/strings'
import { mobileChat } from './mobileChat'

const taskId = 'tma1bcdef1234'

it.each(['任务号 `', '任务 ID 为 ', '**任务编号**：', 'Task ID: ', 'Task number is '])(
  'catches an unverified receipt split across chunks after "%s" and drops the remaining claim',
  (label) => {
    const { mobileChatReply } = mobileChat([], '')
    const stream = Array.from('OK. ' + label + taskId + ' — running')
    const reply = stream.reduce((text, delta) => mobileChatReply(text, delta), '')
    expect(reply).toBe(strings().harness.chat.mobileReceipt)
  },
)

it('allows task IDs in the supplied material, normal prose and unrelated numbers', () => {
  const { mobileChatReply } = mobileChat([{ role: 'user', content: taskId }], '')
  const answer = 'Task ID translation. 任务号：' + taskId + '，见 PR #123。'
  expect(Array.from(answer).reduce((text, delta) => mobileChatReply(text, delta), '')).toBe(answer)
})

it('preserves longer identifiers even when a streamed prefix resembles a task number', () => {
  const answer = 'Task ID: ticket1234567890.'
  for (const chunks of [[answer], Array.from(answer)]) {
    const { mobileChatReply } = mobileChat([], '')
    expect(chunks.reduce((text, delta) => mobileChatReply(text, delta), '')).toBe(answer)
  }
})

it('holds a trailing task number until it can be checked at the end of the reply', () => {
  const { mobileChatReply } = mobileChat([], '')
  const partial = mobileChatReply('已开始。', '任务号 ' + taskId)
  expect(partial).toBe('已开始。任务号 ')
  expect(mobileChatReply(partial)).toBe(strings().harness.chat.mobileReceipt)
})
