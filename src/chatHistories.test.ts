import { expect, it, vi } from 'vitest'
import type { Entry, HarnessEvent, HistoryPage } from '../shared/bridge'
import { MAX_CREATED_BOTS } from '../shared/sidebar'
import { pendingDecisions } from '../shared/decisions'
import { trustOf, trustTally } from '../shared/trust'
import { createChatHistories, decisionEntries } from './chatHistories'
import { harnessState, type Threads } from './harnessState'

const user = (seq: number, text = '消息'): Entry => ({ kind: 'user', seq, at: seq, text })
const transcript = Array.from({ length: 100 }, (_, index) => user(index + 1))

function cache() {
  let threads: Threads = {}
  const histories = createChatHistories((event) => {
    threads = harnessState(threads, event)
  })
  return {
    visit: histories.visit,
    earlier: histories.earlier,
    all: () => Object.values(threads),
    of: (id: string) => threads[id],
    push(event: Extract<HarnessEvent, { kind: 'entry' | 'deleted' | 'unignored' | 'routine-reviews' }>) {
      threads = harnessState(threads, event)
      histories.changed(event)
    },
  }
}

it('keeps full histories by recency, small previews within a separate limit, and never trims the active chat', async () => {
  const chats = cache()
  const read = vi.fn(async () => transcript)
  const count = MAX_CREATED_BOTS + 10
  for (let index = 0; index < count; index++) {
    chats.visit(String(index), read)
    await Promise.resolve()
    chats.visit('frequent', read)
    await Promise.resolve()
  }
  expect(read.mock.calls).toHaveLength(count + 1)
  expect(chats.all().filter((thread) => thread.hasHistory)).toHaveLength(4)
  expect(chats.all().filter((thread) => thread.entries.length === 32)).toHaveLength(MAX_CREATED_BOTS)
  expect(chats.of('0').entries).toEqual([])
  expect(chats.of('frequent').entries).toEqual(transcript)
  const preview = chats.of('10')
  expect(preview.entries).toEqual(transcript.slice(-32))
  expect(preview.historyStats?.joinedAt).toBe(1)
  expect(trustOf(preview.entries, preview.historyStats?.tally)).toEqual(trustOf(transcript))
})

it('evicts an oversized inactive history and gives it the full transcript again on return', async () => {
  const chats = cache()
  const large = Array.from({ length: 100 }, (_, index) => user(index + 1, '字'.repeat(50_000)))
  const read = vi.fn(async () => large)
  chats.visit('first', read)
  await Promise.resolve()
  expect(chats.of('first').entries).toHaveLength(100)
  chats.visit('other', async () => [])
  expect(chats.of('first').entries).toHaveLength(0)
  chats.visit('first', read)
  await Promise.resolve()
  expect(chats.of('first').entries).toHaveLength(100)
  expect(chats.of('first').historyStats).toBeUndefined()
  expect(read).toHaveBeenCalledTimes(2)
})

it('does not retain an unbounded transcript for an unopened bot receiving events', () => {
  const chats = cache()
  for (const entry of transcript) chats.push({ kind: 'entry', botId: 'background', entry })
  expect(chats.of('background').entries).toEqual(transcript.slice(-32))
  expect(chats.of('background').hasHistory).toBe(false)
})

it('does not let a late read from an evicted chat overwrite a more recent visit', async () => {
  const chats = cache()
  const old = Promise.withResolvers<Entry[]>()
  chats.visit('first', () => old.promise)
  for (const id of ['b', 'c', 'd', 'e']) chats.visit(id, async () => [])
  chats.visit('first', async () => [user(2)])
  old.resolve([user(1)])
  await old.promise
  expect(chats.of('first').entries).toEqual([user(2)])
})

it('keeps the cache bounded across failed reads and retries on return', async () => {
  const chats = cache()
  for (let index = 0; index < MAX_CREATED_BOTS + 10; index++) {
    const botId = String(index)
    chats.visit(botId, async () => {
      throw new Error('offline')
    })
    chats.push({ kind: 'entry', botId, entry: user(1) })
    await Promise.resolve()
  }
  chats.visit('online', async () => [])
  expect(chats.all().filter((thread) => thread.entries.length)).toHaveLength(MAX_CREATED_BOTS)
  chats.visit('0', async () => transcript)
  await Promise.resolve()
  expect(chats.of('0').entries).toHaveLength(100)
})

it('applies restorations and routine reviews that arrive during a read', async () => {
  const chats = cache()
  const read = Promise.withResolvers<Entry[]>()
  chats.visit('a', () => read.promise)
  chats.push({ kind: 'unignored', botId: 'a', seq: 1 })
  chats.push({ kind: 'routine-reviews', botId: 'a', reviews: [{ taskId: 'task', replySeq: 3, isUnchanged: true }] })
  read.resolve([
    { kind: 'ask-ignored', ask: 1, seq: 2, at: 2 },
    {
      kind: 'bot',
      text: '结论',
      seq: 3,
      at: 3,
      routineReport: { kind: 'review', taskId: 'task', routineId: 'routine' },
    },
  ])
  await read.promise
  expect(chats.of('a').entries).toMatchObject([{ seq: 3, routineReport: { kind: 'unchanged' } }])
})

it('keeps new live replies visible after a read failure until the user actually switches chats', async () => {
  const chats = cache()
  chats.visit('live', async () => {
    throw new Error('offline')
  })
  await Promise.resolve()
  const reply: Entry = { kind: 'bot', seq: 1, at: 1, text: '答'.repeat(50_000) }
  chats.push({ kind: 'entry', botId: 'live', entry: reply })
  expect(chats.of('live').entries).toEqual([reply])
  chats.visit('other', async () => [])
  expect(chats.of('live').entries).toHaveLength(0)
  chats.visit('live', async () => [reply])
  await Promise.resolve()
  expect(chats.of('live').hasHistory).toBe(true)
})

function page(first: number, last = 100, decisions: Entry[] = []): HistoryPage {
  const entries = transcript.slice(first - 1, last)
  if (first === 1) return { entries }
  const tally = trustTally(transcript, first - 1)
  return { entries, prior: { beforeSeq: first, joinedAt: 1, decisions, tally: { ...tally, completed: [] } } }
}

it('reads just the latest page on a switch and carries the earlier trust and pending ask separately', async () => {
  const chats = cache()
  const history = vi.fn(async () => transcript)
  const ask: Entry = {
    kind: 'tool',
    seq: 1,
    at: 1,
    name: 'ask_user',
    input: {},
    output: { question: '选哪个？', answers: ['左', '右'] },
  }
  const read = vi.fn(async () => page(37, 100, [ask]))
  chats.visit('chat', history, read)
  await Promise.resolve()
  const thread = chats.of('chat')
  expect(history).not.toHaveBeenCalled()
  expect(thread.beforeSeq).toBe(37)
  expect(thread.entries).toEqual(transcript.slice(-64))
  expect(trustOf(thread.entries, thread.historyStats?.tally)).toEqual(trustOf(transcript))
  expect(pendingDecisions(decisionEntries(thread), Date.now())).toMatchObject([{ seq: 1 }])
  chats.push({ kind: 'entry', botId: 'chat', entry: { kind: 'ask-ignored', ask: 1, seq: 101, at: 101 } })
  expect(pendingDecisions(decisionEntries(chats.of('chat')), Date.now())).toEqual([])
  chats.visit('other', history, read)
  chats.visit('chat', history, read)
  expect(read).toHaveBeenCalledTimes(2)
})

it('joins a single earlier page once, keeping live messages and deletes that arrive while scrolling', async () => {
  const chats = cache()
  const earlier = Promise.withResolvers<HistoryPage>()
  const read = vi.fn((_id: string, before?: number) => (before ? earlier.promise : Promise.resolve(page(80))))
  const history = vi.fn(async () => transcript)
  chats.visit('chat', history, read)
  await Promise.resolve()
  const first = chats.earlier('chat')
  const second = chats.earlier('chat')
  expect(read).toHaveBeenCalledTimes(2)
  expect(read).toHaveBeenLastCalledWith('chat', 80)
  chats.push({ kind: 'entry', botId: 'chat', entry: user(101) })
  chats.push({ kind: 'deleted', botId: 'chat', seqs: [70], count: 0, preview: { reply: '', lastAt: 101 } })
  earlier.resolve(page(60, 79))
  expect(await Promise.all([first, second])).toEqual([true, true])
  const thread = chats.of('chat')
  expect(thread.beforeSeq).toBe(60)
  expect(thread.entries).toEqual([...transcript.slice(59).filter((entry) => entry.seq !== 70), user(101)])
  expect(trustOf(thread.entries, thread.historyStats?.tally).messages).toBe(100)
  expect(history).not.toHaveBeenCalled()
})

it('waits for an in-flight page before fulfilling an explicit request for all messages', async () => {
  const chats = cache()
  const history = vi.fn(async () => transcript)
  const read = vi.fn(async (_id: string, before?: number) => (before ? page(20, 69) : page(70)))
  chats.visit('chat', history, read)
  await Promise.resolve()
  const earlier = chats.earlier('chat')
  await Promise.all([earlier, chats.earlier('chat', 0), chats.earlier('chat', 0)])
  expect(history).toHaveBeenCalledOnce()
  expect(chats.of('chat').entries).toEqual(transcript)
  expect(chats.of('chat').beforeSeq).toBeUndefined()
  expect(chats.of('chat').historyStats).toBeUndefined()
})

it('retries a failed older page at the same cursor without discarding the visible page', async () => {
  const chats = cache()
  const read = vi
    .fn(async () => page(20))
    .mockResolvedValueOnce(page(20))
    .mockRejectedValueOnce(new Error('offline'))
    .mockResolvedValueOnce(page(1, 19))
  chats.visit('chat', async () => transcript, read)
  await Promise.resolve()
  expect(await chats.earlier('chat')).toBe(false)
  expect(chats.of('chat').entries).toEqual(transcript.slice(19))
  expect(chats.of('chat').historyError).toContain('offline')
  expect(await chats.earlier('chat')).toBe(true)
  expect(chats.of('chat').entries).toEqual(transcript)
})

it('does not reset a missing history page to the latest window if it receives a late deletion from an earlier page', async () => {
  const chats = cache()
  const history = vi.fn(async () => transcript.filter((entry) => entry.seq !== 2))
  const read = vi.fn(async () => page(36))
  chats.visit('chat', history, read)
  await Promise.resolve()
  chats.push({ kind: 'deleted', botId: 'chat', seqs: [2], count: 0, preview: { reply: '', lastAt: 100 } })
  await Promise.resolve()
  const thread = chats.of('chat')
  expect(trustOf(thread.entries, thread.historyStats?.tally).messages).toBe(99)
  expect(thread.entries.at(-1)).toEqual(user(100))
})

it('does not let a response to an earlier page append to a new window after eviction', async () => {
  const chats = cache()
  const older = Promise.withResolvers<HistoryPage>()
  const read = vi
    .fn(async () => page(50))
    .mockResolvedValueOnce(page(50))
    .mockReturnValueOnce(older.promise)
  chats.visit('chat', async () => [], read)
  await Promise.resolve()
  const pending = chats.earlier('chat')
  for (const bot of ['a', 'b', 'c', 'd', 'chat']) chats.visit(bot, async () => [], read)
  await Promise.resolve()
  older.resolve(page(1, 49))
  expect(await pending).toBe(false)
  expect(chats.of('chat').beforeSeq).toBe(50)
  expect(chats.of('chat').entries).toEqual(transcript.slice(49))
})
