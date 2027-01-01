// @vitest-environment node
import { expect, it } from 'vitest'
import type { MobileGrant } from '../shared/mobile'
import { canRepeatReport } from './mobileConnections'

const phone: MobileGrant = {
  id: 'local',
  phone: 'Phone',
  botIds: ['chief', 'secretary'],
  recipient: 'model',
  digest: 'local',
  permissions: ['read', 'handoff', 'core', 'materials', 'reports', 'routines'],
  remote: {
    id: 'remote',
    host: '100.64.0.1',
    digest: 'remote',
    isEnabled: true,
    botIds: ['chief'],
    recipient: 'model',
    permissions: ['read', 'handoff', 'core', 'materials', 'reports', 'routines'],
  },
}

it.each(['local', 'remote'])('runs a phone report under the original %s grant', (grant) => {
  expect(canRepeatReport([phone], grant, 'chief', 'model')).toBe(true)
})

it('does not borrow the local grant if the remote grant no longer matches', () => {
  const remote = phone.remote
  if (!remote) throw new Error('Missing remote grant')
  expect(canRepeatReport([phone], 'remote', 'secretary', 'model')).toBe(false)
  expect(canRepeatReport([phone], 'remote', 'chief', 'changed')).toBe(false)
  expect(canRepeatReport([{ ...phone, remote: undefined }], 'remote', 'chief', 'model')).toBe(false)
  expect(canRepeatReport([{ ...phone, remote: { ...remote, isEnabled: false } }], 'remote', 'chief', 'model')).toBe(
    false,
  )
  for (const permission of remote.permissions ?? []) {
    const permissions = remote.permissions?.filter((value) => value !== permission)
    expect(canRepeatReport([{ ...phone, remote: { ...remote, permissions } }], 'remote', 'chief', 'model')).toBe(false)
  }
})
