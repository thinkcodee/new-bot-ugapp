// @vitest-environment node
import { DatabaseSync } from 'node:sqlite'
import { onTestFinished, expect, it, vi } from 'vitest'
import { pendingDecisions } from '../shared/decisions'
import { trustOf } from '../shared/trust'
import { createStore } from './store'

const question = { kind: 'tool' as const, name: 'ask_user', output: { question: 'When?', answers: ['Now', 'Later'] } }
function store() {
  const result = createStore(':memory:')
  onTestFinished(() => result.close())
  return result
}

function replies(chat: ReturnType<typeof createStore>, count: number) {
  for (let index = 0; index < count; index++) chat.append('chief', { kind: 'bot', text: String(index) })
}

it('reads recent history by sequence without loading the full conversation or parsing old replies', () => {
  const chat = store()
  replies(chat, 400)
  const parse = vi.spyOn(JSON, 'parse')
  const page = chat.historyPage('chief')
  const parsed = parse.mock.calls.length
  parse.mockRestore()
  expect(parsed).toBeLessThan(80)
  expect(page.entries).toEqual(chat.history('chief').slice(-64))
  expect(page.prior?.beforeSeq).toBe(337)
  chat.append('chief', { kind: 'bot', text: 'sent since the first page' })
  expect(chat.historyPage('chief', page.prior?.beforeSeq).entries).toEqual(chat.history('chief').slice(-129, -65))
})

it('keeps earlier pages reachable across deleted holes and hidden or invalid tool records', () => {
  const chat = store()
  chat.append('other', { kind: 'user', text: 'other' })
  replies(chat, 140)
  chat.deleteMessages('chief', [2, 5, 73, 136])
  for (let index = 0; index < 70; index++) {
    chat.append('chief', { kind: 'tool', name: 'fetch_url', output: 'page' })
    chat.append('chief', { kind: 'tool', name: 'start_task', output: { error: 'invalid' } })
    chat.append('chief', { kind: 'file-edit', path: 'notes', content: 'private' })
  }
  const latest = chat.historyPage('chief')
  const middle = chat.historyPage('chief', latest.prior?.beforeSeq)
  const earliest = chat.historyPage('chief', middle.prior?.beforeSeq)
  expect(latest.entries.filter((entry) => entry.kind === 'bot')).toHaveLength(64)
  expect(JSON.stringify(latest)).not.toContain('private')
  expect([...earliest.entries, ...middle.entries, ...latest.entries]).toEqual(chat.history('chief'))
  expect(earliest.prior).toBeUndefined()
  expect(chat.historyPage('chief', 1)).toEqual({ entries: [] })
})

it('returns only pending asks from the prefix, including a question answered on a later page', () => {
  const chat = store()
  const first = chat.append('chief', question)
  const ignored = chat.append('chief', question)
  chat.append('chief', { kind: 'ask-ignored', ask: ignored.seq })
  const answered = chat.append('chief', question)
  chat.append('chief', { kind: 'user', quote: { seq: answered.seq, text: 'When?' }, text: 'secret' })
  const pending = chat.append('chief', question)
  replies(chat, 80)
  chat.append('chief', { kind: 'user', quote: { seq: first.seq, text: 'When?' }, text: 'Now' })
  const { prior, entries } = chat.historyPage('chief')
  expect(prior?.decisions).toEqual([first, pending])
  expect(pendingDecisions([...(prior?.decisions ?? []), ...entries], Date.now())).toEqual(chat.decisions('chief'))
  expect(JSON.stringify(prior)).not.toContain('secret')
  chat.unignoreAsk('chief', ignored.seq)
  expect(chat.historyPage('chief').prior?.decisions).toEqual([first, ignored, pending])
})

it('keeps levels, original joining time and completed flows correct as the page boundary changes', () => {
  const chat = store()
  const result = {
    kind: 'task-result',
    taskId: 'task',
    title: 'work',
    text: 'done',
    status: 'done',
    flowId: 'f1',
  } as const
  const first = chat.append('chief', { kind: 'bot', text: 'hello' })
  chat.append('chief', { kind: 'tool', name: 'save_flow', output: { saved: 'f1', isNew: true, mention: 'f1' } })
  chat.append('chief', result)
  for (let index = 0; index < 25; index++) chat.append('chief', { kind: 'user', text: 'input' })
  chat.deleteMessages('chief', [4, 5])
  replies(chat, 150)
  chat.append('chief', result)
  const latest = chat.historyPage('chief')
  const earlier = chat.historyPage('chief', latest.prior?.beforeSeq)
  for (const page of [latest, earlier]) {
    const stats = page.prior
    if (!stats) throw new Error('missing prefix')
    const tally = { ...stats.tally, completed: new Set(stats.tally.completed) }
    const history = chat.history('chief')
    expect(stats.joinedAt).toBe(first.at)
    expect(stats.tally.completed).toEqual(['f1'])
    expect(
      trustOf(
        history.filter((entry) => entry.seq >= stats.beforeSeq),
        tally,
      ),
    ).toEqual(trustOf(history))
  }
})

it('keeps a routine result and its reply together and checks the preceding input across the boundary', () => {
  const chat = store()
  replies(chat, 5)
  chat.append('chief', {
    kind: 'task-result',
    taskId: 't1',
    title: 'check',
    status: 'done',
    text: 'No changes.',
    isUnchanged: true,
    routineId: 'r1',
  })
  chat.append('chief', { kind: 'bot', text: 'No changes.' })
  replies(chat, 63)
  expect(chat.historyPage('chief').entries[0].kind).toBe('task-result')
  expect(chat.historyPage('chief').entries[1]).toMatchObject({ routineReport: { taskId: 't1' } })
  chat.append('chief', { kind: 'user', text: 'question' })
  chat.append('chief', {
    kind: 'task-result',
    taskId: 't2',
    title: 'check',
    status: 'done',
    text: 'No changes.',
    isUnchanged: true,
    routineId: 'r1',
  })
  chat.append('chief', { kind: 'bot', text: 'No changes.' })
  replies(chat, 63)
  expect(chat.historyPage('chief').entries[1]).not.toHaveProperty('routineReport')
})

it('uses a descending primary-key range without a temporary sort for the bounded tail read', () => {
  const prepare = vi.spyOn(DatabaseSync.prototype, 'prepare')
  const chat = store()
  const sql = prepare.mock.calls.find(
    ([query]) => query.includes('seq < ?') && query.includes('order by seq desc limit'),
  )?.[0]
  const database = prepare.mock.contexts[0]
  prepare.mockRestore()
  if (!sql || !(database instanceof DatabaseSync)) throw new Error('missing keyset query')
  chat.historyPage('chief')
  const plan = database.prepare(`explain query plan ${sql}`).all()
  expect(plan.some((row) => String(row.detail).includes('transcript_id=? AND seq<?'))).toBe(true)
  expect(plan.some((row) => String(row.detail).includes('TEMP B-TREE'))).toBe(false)
})

it('retains the last model fallback before the page in case a newer reply is deleted', () => {
  const chat = store()
  const old = chat.append('chief', { kind: 'bot', model: 'used', fallbackFrom: 'chosen', text: 'private' })
  for (let index = 0; index < 80; index++) chat.append('chief', { kind: 'user', text: 'hello' })
  const prior = chat.historyPage('chief').prior
  expect(prior?.lastFallback).toEqual({ model: 'used', fallbackFrom: 'chosen' })
  expect(JSON.stringify(prior)).not.toContain('private')
  chat.append('chief', { kind: 'bot', text: 'newer' })
  expect(chat.historyPage('chief').prior?.lastFallback).toEqual({ model: 'used', fallbackFrom: 'chosen' })
  chat.deleteMessages('chief', [old.seq, 82])
  expect(chat.historyPage('chief').prior?.lastFallback).toBeUndefined()
})

it('counts earlier messages without parsing their text and refreshes the tally after deletion', () => {
  const chat = store()
  const first = chat.append('chief', { kind: 'bot', text: 'hello' })
  for (let index = 0; index < 120; index++) chat.append('chief', { kind: 'user', text: 'old-content' })
  replies(chat, 100)
  const parse = vi.spyOn(JSON, 'parse')
  const prior = chat.historyPage('chief').prior
  const parsed = parse.mock.calls.some(([text]) => text.includes('old-content'))
  parse.mockRestore()
  expect(parsed).toBe(false)
  expect(prior?.tally.messages).toBe(120)
  expect(chat.historyPage('chief').prior).toEqual(prior)
  chat.deleteMessages('chief', [first.seq, 2])
  expect(chat.historyPage('chief').prior?.tally.messages).toBe(119)
})

it('bounds a long run of hidden events without replacing the latest reply with an empty chat', () => {
  const chat = store()
  replies(chat, 8)
  for (let index = 0; index < 300; index++)
    chat.append('chief', { kind: 'file-edit', path: 'file', content: 'changed' })
  const hidden = chat.historyPage('chief')
  expect(hidden.entries.some((entry) => entry.kind === 'bot')).toBe(true)
  chat.append('chief', { kind: 'bot', text: 'most recent' })
  const latest = chat.historyPage('chief')
  expect(latest.entries).toHaveLength(256)
  expect(latest.entries.at(-1)).toMatchObject({ text: 'most recent' })
  expect([...chat.historyPage('chief', latest.prior?.beforeSeq).entries, ...latest.entries]).toEqual(
    chat.history('chief'),
  )
})

it('keeps parsing bounded across mixed history pages, appends and deletions', () => {
  const chat = store()
  for (let index = 0; index < 1200; index++) {
    chat.append('chief', { kind: 'user', text: 'input' })
    chat.append('chief', { kind: 'bot', text: 'reply' })
  }
  const measure = (before?: number) => {
    const parse = vi.spyOn(JSON, 'parse')
    const page = chat.historyPage('chief', before)
    const parsed = parse.mock.calls.length
    parse.mockRestore()
    expect(parsed).toBeLessThan(200)
    const prior = page.prior
    if (!prior) throw new Error('missing prefix')
    const history = chat.history('chief')
    expect(
      trustOf(
        history.filter((entry) => entry.seq >= prior.beforeSeq),
        { ...prior.tally, completed: new Set(prior.tally.completed) },
      ),
    ).toEqual(trustOf(history))
    return prior.beforeSeq
  }
  const first = measure()
  measure(first)
  chat.deleteMessages('chief', [1, 2, 255, 257, 2261])
  chat.append('chief', { kind: 'user', text: 'more' })
  measure()
  expect(chat.trust('chief')).toEqual(trustOf(chat.history('chief')))
})

it('counts each flow first run once across summarized blocks, deletion and a partial page', () => {
  const chat = store()
  for (const flowId of ['first', 'second', 'first', 'first']) {
    chat.append('chief', { kind: 'task-result', taskId: 'task', title: 'test', text: 'ok', status: 'done', flowId })
    for (let count = 0; count < 7; count++) chat.append('chief', { kind: 'user', text: 'hi' })
    replies(chat, 120)
  }
  chat.deleteMessages('chief', [3, 132, 250])
  expect(chat.trust('chief')).toEqual(trustOf(chat.history('chief')))
  const { entries, prior } = chat.historyPage('chief')
  if (!prior) throw new Error('missing prefix')
  expect(prior.tally.completed).toEqual(['first', 'second'])
  expect(trustOf(entries, { ...prior.tally, completed: new Set(prior.tally.completed) })).toEqual(
    trustOf(chat.history('chief')),
  )
})
