import { expect, it } from 'vitest'
import { MobileFrame } from '../shared/mobile'
import { MAX_CREATED_BOTS } from '../shared/sidebar'
import { mobileSnapshot } from './mobileSnapshot'

const bots = Array.from({ length: MAX_CREATED_BOTS + 1 }, (_, index) => ({ id: 'bot' + index, name: 'Bot ' + index }))
const thread = (id: string) => ({ id, messages: [], questions: [], tasks: [], reply: null })
const snapshot: Extract<MobileFrame, { kind: 'session' }> = {
  kind: 'session',
  protocol: 5,
  seq: 3,
  grant: '04c4c89e-b4fb-48f2-b70d-1545d58085c7',
  recipient: null,
  permissions: ['read'],
  bots,
  threads: bots.map((bot) => thread(bot.id)),
}

it('sends every bot in the largest roster in ordered, non-overlapping batches with a single sequence', () => {
  const frames = [...mobileSnapshot(snapshot)].map((line) => MobileFrame.parse(JSON.parse(line.slice(6))))
  const ids: string[] = []
  for (const frame of frames) {
    if (frame.kind !== 'session') throw new Error('Expected session')
    expect(frame.seq).toBe(3)
    expect(frame.batch).toEqual({ offset: ids.length, total: bots.length })
    expect(frame.bots.length).toBeLessThanOrEqual(8)
    ids.push(...frame.threads.map((item) => item.id))
  }
  expect(ids).toEqual(bots.map((bot) => bot.id))
})

it('splits large batches to fit the native line limit without shortening messages', () => {
  const messages = Array.from({ length: 16 }, (_, index) => ({
    seq: index + 1,
    text: '\u0001'.repeat(2000),
    isUser: true,
  }))
  const visible = bots.slice(0, 8)
  const threads = visible.map((bot) => ({ ...thread(bot.id), messages }))
  const lines = [...mobileSnapshot({ ...snapshot, bots: visible, threads })]
  expect(lines.length).toBeGreaterThan(1)
  const decoded = lines.flatMap((line) => {
    expect(Buffer.byteLength(line)).toBeLessThanOrEqual(1048576)
    const frame = MobileFrame.parse(JSON.parse(line.slice(6)))
    if (frame.kind !== 'session') throw new Error('Expected session')
    return frame.threads
  })
  expect(decoded).toEqual(threads)
})

it('publishes an empty snapshot when the last authorized bot leaves', () => {
  const lines = [...mobileSnapshot({ ...snapshot, bots: [], threads: [] })]
  expect(lines).toHaveLength(1)
  expect(JSON.parse(lines[0].slice(6))).toMatchObject({ bots: [], threads: [], batch: { offset: 0, total: 0 } })
})

it('includes the authorized desktop groups only in the first batch', () => {
  const groups = [{ kind: 'other', ids: bots.map((bot) => bot.id) }] satisfies Extract<
    MobileFrame,
    { kind: 'session' }
  >['groups']
  const lines = [...mobileSnapshot({ ...snapshot, protocol: 6, groups, permissions: ['read', 'history'] })]
  expect(JSON.parse(lines[0].slice(6)).groups).toEqual(groups)
  for (const line of lines.slice(1)) expect(JSON.parse(line.slice(6))).not.toHaveProperty('groups')
})
