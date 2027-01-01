import { expect, it } from 'vitest'
import { deviceStatus, type Phone } from './phoneStatus'

const phone: Phone = { id: 'one', phone: 'iPhone', isOnline: false, botIds: [] }
const remote = { id: 'remote', isEnabled: true, isAvailable: false, isOnline: false, botIds: [] }

it('leaves the device icon unmarked before the first status update', () => {
  expect(deviceStatus().mark).toBeNull()
})

it('leaves the device icon unmarked when phone access is off even if remote access is unavailable', () => {
  expect(deviceStatus({ isOn: false, phones: [{ ...phone, remote }] }).mark).toBeNull()
})

it('leaves the device icon unmarked when a paired phone is offline', () => {
  expect(deviceStatus({ isOn: true, phones: [phone] }).mark).toBeNull()
})

it('shows a warning when remote access is unavailable and no phone is online', () => {
  expect(deviceStatus({ isOn: true, phones: [{ ...phone, remote }] }).mark).toBe('issue')
})

it('shows the online dot when a phone connects locally despite a remote issue', () => {
  expect(deviceStatus({ isOn: true, phones: [{ ...phone, remote, isOnline: true }] }).mark).toBe('live')
})
