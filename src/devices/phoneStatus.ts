import type { MobileView } from '../../shared/mobile'
import { strings } from '../../shared/strings'

export type Phone = MobileView['phones'][number]
export type Connection = 'off' | 'offline' | 'local' | 'remote'

export function phoneStatus(isOn: boolean, phone: Phone): Connection {
  if (!isOn) return 'off'
  const remote = phone.remote
  if (remote?.isOnline && remote.isEnabled && remote.isAvailable) return 'remote'
  return phone.isOnline ? 'local' : 'offline'
}

export function isAndroidPhone(phone: Phone) {
  return /android|pixel/i.test(phone.phone)
}

export function distinguishPhones(view: MobileView) {
  if (view.phones.length < 2) return view
  const names = new Set<string>()
  const repeated = new Set<string>()
  for (const { phone } of view.phones) {
    if (names.has(phone)) repeated.add(phone)
    names.add(phone)
  }
  if (!repeated.size) return view
  const phones = view.phones.map((item) =>
    repeated.has(item.phone) ? { ...item, phone: item.phone + ' · ' + item.id.slice(-4) } : item,
  )
  return { ...view, phones }
}

export function connectionLabel(connection: Connection) {
  const {
    deviceManager,
    devices: { mobile },
  } = strings()
  return {
    off: deviceManager.off,
    offline: mobile.offline,
    local: deviceManager.local,
    remote: mobile.remoteConnected,
  }[connection]
}

export function deviceStatus(view?: Pick<MobileView, 'isOn' | 'phones'>) {
  const {
    deviceManager,
    devices: { mobile },
  } = strings()
  if (!view?.isOn) return { label: mobile.remoteOff, mark: null, count: 0 }
  let count = 0
  let remoteCount = 0
  let hasIssue = false
  let single = ''
  for (const phone of view.phones) {
    const connection = phoneStatus(view.isOn, phone)
    if (phone.remote?.isEnabled && !phone.remote.isAvailable) hasIssue = true
    if (connection === 'remote') remoteCount++
    if (connection === 'remote' || connection === 'local') {
      count++
      if (count === 1) single = phone.phone + ' · ' + connectionLabel(connection)
    }
  }
  if (count) return { label: count === 1 ? single : deviceManager.online(count, remoteCount), mark: 'live', count }
  if (hasIssue) return { label: mobile.remoteDisconnected, mark: 'issue', count }
  return {
    label: view.phones.length ? deviceManager.allOffline(view.phones.length) : deviceManager.none,
    mark: null,
    count,
  }
}
