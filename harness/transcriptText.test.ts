import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { expect, it } from 'vitest'
import { entryText, toMessages } from './transcriptText'
import type { HarnessState } from './types'
import { createWorkspace } from './workspace'

const emptyLibrary = () => createWorkspace(fs.mkdtempSync(path.join(os.tmpdir(), 'transcript-')))

const stamp = { seq: 1, at: 0 }
const state: HarnessState = { userFacts: [], bots: {}, roster: [], pending: [], onboardedAt: null }

it('replays the actual task receipt and its initial status without replaying the brief', () => {
  const note = entryText({
    ...stamp,
    kind: 'tool',
    name: 'start_task',
    input: { title: '发布', botId: 'writer', brief: '不要回放任务正文' },
    output: { taskId: 'tmybahd4tpbgr', status: 'waiting' },
  })
  expect(note).toContain('tmybahd4tpbgr')
  expect(note).toContain('writer')
  expect(note).toContain('发布')
  expect(note).toContain('排队')
  expect(note).not.toContain('不要回放任务正文')
})

it('distinguishes a task proposal from the user’s decision and from a task receipt', () => {
  const blocked = entryText({ ...stamp, kind: 'tool', name: 'start_task', output: { needsApproval: true } })
  expect(blocked).toContain('未创建')
  const task = { title: '发版', brief: '不能再次派单', botId: 'writer', sourceSeq: 1, offer: 'offer' }
  const question = { question: '是否发布？', answers: ['同意', '拒绝'], task }
  const pending = entryText({ ...stamp, kind: 'tool', name: 'ask_user', input: question, output: question })
  expect(pending).toContain('待确认')
  expect(pending).not.toContain(task.brief)
  const decision = { ...stamp, kind: 'ask-ignored', ask: 1, isAutomatic: true } as const
  const rejected = entryText({ ...decision, taskDecision: { offer: 'offer', isAccepted: false } })
  expect(rejected).toContain('拒绝')
  const accepted = entryText({ ...decision, taskDecision: { offer: 'offer', isAccepted: true, taskId: 't1' } })
  expect(accepted).toContain('t1')
  expect(accepted).toContain('不要重复')
  const expired = entryText({ ...decision, taskDecision: { offer: 'offer', isAccepted: false, isExpired: true } })
  expect(expired).toContain('失效')
  expect(expired).not.toContain('拒绝')
  const missing = entryText({ ...decision, taskDecision: { offer: 'offer', isAccepted: true } })
  expect(missing).not.toContain('已创建')
  expect(missing).not.toContain('undefined')
})

it('notes how long a successful result was, not the result itself', () => {
  const note = entryText({
    ...stamp,
    kind: 'tool',
    name: 'read_file',
    input: { path: 'a.md' },
    output: 'z'.repeat(500),
  })
  expect(note).toBe('调用了 read_file（参数 {"path":"a.md"}），当时拿到了 500 字的结果（这里不再重复原文）')
})

it('clips a long failure message, which can carry the whole rejected input', () => {
  const error = `Invalid input for tool write_file: ${'x'.repeat(30_000)}`
  const note = entryText({ ...stamp, kind: 'tool', name: 'write_file', input: {}, output: { error } })
  expect(note.startsWith('调用 write_file 失败（参数 {}）：Invalid input for tool write_file')).toBe(true)
  expect(note.length).toBeLessThan(300)
})

it('tells the model a task result is not from the user and where its run is recorded', () => {
  const [message] = toMessages(
    'chief',
    [{ ...stamp, kind: 'task-result', taskId: 't1', title: '日报', status: 'failed', text: '网页打不开' }],
    state,
    emptyLibrary(),
  )
  expect(message).toEqual({
    role: 'user',
    content:
      '（任务「日报」[t1] 失败了，不要自动重跑或触发依赖操作，这是任务交回的结论，不是用户发的；过程从 t1#1 开始，可以用 read_history 打开）\n网页打不开',
  })
})

it('tells the model which of its asks the user ignored, and that it was not the user writing', () => {
  const [message] = toMessages('chief', [{ ...stamp, kind: 'ask-ignored', ask: 7 }], state, emptyLibrary())
  expect(message).toEqual({
    role: 'user',
    content:
      '（系统记录，不是用户发的）用户忽略了你在 chief#7 放到他面前的那件事：没有选，也不用再等他；除非情况变了，别再问同一件。',
  })
})

it('names attached files by their library path and sends the images that are still there as images', () => {
  const library = emptyLibrary()
  library.write('uploads/a/图.png', new Uint8Array([1, 2]))
  const [message] = toMessages(
    'chief',
    [
      {
        ...stamp,
        kind: 'user',
        text: '看看',
        attachments: ['uploads/a/图.png', 'uploads/b/表.csv', 'uploads/c/删了.jpg'],
      },
    ],
    state,
    library,
  )
  expect(message).toEqual({
    role: 'user',
    content: [
      {
        type: 'text',
        text: '看看\n\n（用户附上的文件，已存进本地资料库：uploads/a/图.png、uploads/b/表.csv、uploads/c/删了.jpg）',
      },
      { type: 'file', data: Buffer.from([1, 2]), mediaType: 'image/png' },
    ],
  })
})

it('tells the model which mini app the user had open, and which one sent a message for them', () => {
  const sent = (isSentByApp: boolean) =>
    toMessages(
      'chief',
      [{ ...stamp, kind: 'user', text: '改一下', miniApp: { id: 'a1', name: '收入汇总', version: 2, isSentByApp } }],
      state,
      emptyLibrary(),
    )[0]
  expect(sent(false)).toEqual({ role: 'user', content: '（用户发这条消息时开着小程序「收入汇总」[a1] v2）\n改一下' })
  expect(sent(true)).toEqual({ role: 'user', content: '（这条是用户在小程序「收入汇总」[a1] 里点按钮发出的）\n改一下' })
})
