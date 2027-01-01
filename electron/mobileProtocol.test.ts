import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'
import { z } from 'zod'
import { MobileAction, Permissions } from '../shared/mobileSession'
import { MobileApproval, MobileFrame, MobileRequest } from '../shared/mobile'

const samples = z
  .array(z.object({ valid: z.boolean(), frame: z.unknown() }))
  .parse(JSON.parse(readFileSync('docs/mobile-protocol.json', 'utf8')))
it.each(samples)('accepts only negotiated read-only phone frames %#', ({ valid, frame }) => {
  expect(MobileFrame.safeParse(frame).success).toBe(valid)
})
it('rejects ambiguous versions, additional permissions and client-selected bot scopes', () => {
  const read = { versions: [1], capability: 'botNames' }
  expect(MobileRequest.parse(read)).toEqual(read)
  for (const change of [
    { versions: [] },
    { versions: [1, 1] },
    { versions: [0] },
    { capability: 'write' },
    { botIds: ['chief'] },
    { action: 'send' },
  ]) {
    expect(MobileRequest.safeParse({ ...read, ...change }).success).toBe(false)
  }
})

it('keeps desktop execution out of pairing and requires a separate grant with read and send', () => {
  const permissions = ['read', 'send', 'execute']
  expect(Permissions.parse(permissions)).toEqual(permissions)
  expect(Permissions.safeParse(['read', 'execute']).success).toBe(false)
  expect(MobileApproval.safeParse({ code: '418263', botIds: ['chief'], permissions }).success).toBe(false)
})

it('only accepts explicit desktop mode for a chat message or an answer', () => {
  const send = { kind: 'send', botId: 'chief', operation: 'a'.repeat(32), text: 'Go' }
  const desktop = { ...send, desktop: true }
  const answer = { ...desktop, kind: 'answer', seq: 3, at: 100 }
  expect(MobileAction.parse(send)).toEqual(send)
  expect(MobileAction.parse(desktop)).toEqual(desktop)
  expect(MobileAction.parse(answer)).toEqual(answer)
  for (const change of [{ desktop: false }, { useDuty: true }, { kind: 'handoff' }]) {
    expect(MobileAction.safeParse({ ...desktop, ...change }).success).toBe(false)
  }
})
