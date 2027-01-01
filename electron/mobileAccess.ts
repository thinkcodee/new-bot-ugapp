import { isExtra, Permissions } from '../shared/mobileSession'
import type { MobileSession } from '../shared/mobileSession'
import { randomBytes, randomUUID } from 'node:crypto'
import type { ServerResponse } from 'node:http'
import { z } from 'zod'
import {
  canSendToModel,
  MAX_MOBILE_THREADS,
  MobileApproval,
  MobileBotIds,
  type MobileGrant,
  type MobilePair,
  type MobileView,
} from '../shared/mobile'
import { strings } from '../shared/strings'
import { mobileIdentity } from './mobileIdentity'
import { createMobileServer, rejectMobile } from './mobileServer'
import { createMobileConnections, digest, reply } from './mobileConnections'
import { createMobileTunnel } from './mobileTunnel'

interface Options {
  home: string
  host: () => string | undefined
  port: number
  bots: () => MobileView['bots']
  recipient: () => { label: string; id: string } | null
  session: MobileSession
  changed: (view: MobileView) => void
}
interface Pending {
  id: string
  phone: string
  code: string
  canChoose: boolean
  canWork: boolean
  canHandoff: boolean
  canBatch: boolean
  recipient: ReturnType<Options['recipient']>
  response: ServerResponse
}
const INVITE_MS = 120_000
export function createMobileAccess({ home, host, port, bots, changed, session, recipient }: Options) {
  let stored: ReturnType<typeof mobileIdentity> | undefined
  const identity = () => (stored ??= mobileIdentity(home))
  const phones = () => identity().phones()
  const connections = createMobileConnections({ bots, recipient, session, phones, emit, revoke })
  const tunnel = createMobileTunnel({
    port,
    identity,
    connections,
    offline: () => {
      if (tailscale) cancel('offline')
      for (const phone of phones()) if (phone.remote) connections.disconnect(phone.remote.id)
      emit()
    },
  })
  let tailscale: MobileView['tailscale']
  let revision = 0
  let inviting = false
  let server: ReturnType<typeof createMobileServer> | undefined
  let address = ''
  let pin = ''
  let certificate = ''
  let invite: string | null = null
  let attempts = 0
  let deadline = 0
  let isInterrupted = false
  let expiry: NodeJS.Timeout | undefined
  let pending: Pending | null = null
  function view(): MobileView {
    return {
      isOn: Boolean(server?.listening),
      ...(tailscale && { tailscale }),
      ...(isInterrupted && { isInterrupted }),
      ...(deadline && { expiresAt: deadline }),
      invitation: invite ? (tailscale ? 'NBT1 ' + tailscale.host : 'NB1 ' + address) + ' ' + pin + ' ' + invite : null,
      pending: pending
        ? {
            id: pending.id,
            phone: pending.phone,
            canChoose: pending.canChoose,
            canHandoff: pending.canHandoff,
            ...(pending.canWork && { canWork: true }),
            ...(pending.canBatch && { canBatch: true }),
            recipient: pending.recipient?.label ?? null,
          }
        : null,
      phones: identity()
        .phones()
        .map(({ id, phone, botIds, permissions, remote }) => ({
          id,
          phone,
          botIds,
          ...(permissions && { permissions }),
          isOnline: connections.online(id),
          ...(remote && {
            remote: {
              id: remote.id,
              isEnabled: remote.isEnabled,
              isAvailable: tunnel.host() === remote.host,
              isOnline: connections.online(remote.id),
              botIds: remote.botIds,
              permissions: remote.permissions,
            },
          }),
        })),
      bots: bots(),
    }
  }
  function emit() {
    if (
      !inviting &&
      !tailscale &&
      tunnel.host() &&
      !phones().some(({ remote }) => remote?.isEnabled && remote.host === tunnel.host())
    )
      tunnel.close()
    changed(view())
  }
  function unavailable() {
    return new Error(strings().devices.mobile.tailscaleUnavailable)
  }
  function mismatch() {
    return new Error(strings().devices.mobile.mismatch)
  }
  async function inviteRemote(value: unknown) {
    const id = z.uuid().parse(value)
    if (!server?.listening || !phones().some((phone) => phone.id === id)) throw mismatch()
    cancel()
    const expected = revision
    inviting = true
    const host = await tunnel.open().finally(() => {
      if (revision === expected) inviting = false
    })
    if (expected !== revision || !server?.listening || !phones().some((phone) => phone.id === id)) {
      emit()
      throw mismatch()
    }
    issue({ phoneId: id, host, pin })
  }

  function cancel(reason: 'denied' | 'expired' | 'offline' = 'denied') {
    isInterrupted = reason === 'offline' && Boolean(deadline)
    revision++
    inviting = false
    tailscale = undefined
    clearTimeout(expiry)
    invite = null
    if (pending) rejectMobile(pending.response, reason)
    pending = null
    deadline = 0
  }
  function issue(remote?: MobileView['tailscale']) {
    if (!server?.listening) throw new Error(strings().devices.mobile.unavailable)
    cancel()
    tailscale = remote
    invite = randomBytes(16).toString('base64url')
    attempts = 0
    deadline = Date.now() + INVITE_MS
    expiry = setTimeout(() => {
      cancel('expired')
      emit()
    }, INVITE_MS)
    emit()
  }
  function pair(request: z.infer<typeof MobilePair>, response: ServerResponse, token?: string) {
    if (!invite || Date.now() >= deadline) return rejectMobile(response, 'expired')
    const phone = phones().find((item) => item.id === tailscale?.phoneId)
    if (
      request.invite !== invite ||
      (tailscale
        ? !token ||
          !phone ||
          phone.digest !== digest(token) ||
          request.tailscaleHost !== tailscale.host ||
          tunnel.host() !== tailscale.host
        : request.tailscaleHost !== undefined || token !== undefined)
    ) {
      if (++attempts >= 5) {
        cancel('expired')
        emit()
      }
      return rejectMobile(response, 'expired')
    }
    invite = null
    const id = randomUUID()
    const target = recipient()
    pending = {
      id,
      phone: phone?.phone ?? request.phone,
      code: request.code,
      recipient: phone && phone.recipient !== target?.id ? null : target,
      canChoose: request.versions.includes(2),
      canHandoff: request.versions.includes(3),
      canWork: request.versions.includes(4),
      canBatch: request.versions.includes(5),
      response,
    }
    response.setTimeout(INVITE_MS + 1000)
    response.once('close', () => {
      if (pending?.id === id) {
        pending = null
        cancel('offline')
        emit()
      }
    })
    emit()
  }
  function answer(requestId: unknown, value: unknown) {
    if (!pending || pending.id !== z.uuid().parse(requestId)) throw new Error(strings().devices.mobile.expired)
    const { phone, response, code } = pending
    if (Date.now() >= deadline || response.destroyed) {
      cancel('expired')
      emit()
      throw new Error(strings().devices.mobile.expired)
    }
    const approval = MobileApproval.nullable().parse(value)
    const sends = canSendToModel(approval?.permissions ?? [])
    const destination = sends ? pending.recipient : null
    const current = new Set(bots().map((bot) => bot.id))
    const parent = phones().find((item) => item.id === tailscale?.phoneId)
    if (
      !approval ||
      (tailscale &&
        (!parent ||
          tunnel.host() !== tailscale.host ||
          approval.botIds.some((id) => !parent.botIds.includes(id)) ||
          approval.permissions?.some((item) => !parent.permissions?.includes(item)) ||
          (sends && destination?.id !== parent.recipient))) ||
      (approval.permissions?.length &&
        (!pending.canChoose || (!pending.canBatch && approval.botIds.length > MAX_MOBILE_THREADS))) ||
      (approval.permissions?.some(isExtra) && !pending.canWork) ||
      (approval.permissions?.includes('handoff') && !pending.canHandoff) ||
      (sends && (!destination || destination.id !== recipient()?.id)) ||
      approval.code !== code ||
      !approval.botIds.every((id) => current.has(id))
    ) {
      cancel()
      emit()
      if (approval) throw new Error(strings().devices.mobile.mismatch)
      return
    }

    const token = randomBytes(32).toString('base64url')
    const grant = {
      id: randomUUID(),
      botIds: approval.botIds,
      ...(approval.permissions?.length ? { permissions: approval.permissions } : {}),
      ...(destination && { recipient: destination.id }),
      digest: digest(token),
    }
    if (tailscale && parent) {
      const remote = { ...grant, host: tailscale.host, isEnabled: true }
      replace(parent, { ...parent, remote })
      if (parent.remote) connections.disconnect(parent.remote.id, true)
    } else {
      identity().update([...phones(), { ...grant, phone }])
    }
    pending = null
    cancel()
    reply(response, { kind: 'grant', token, protocol: 1, botNames: 1 })
    emit()
  }
  function replace(previous: MobileGrant, next: MobileGrant) {
    identity().update(phones().map((item) => (item === previous ? next : item)))
  }
  function grantExecution(value: unknown, confirmed: unknown) {
    const id = z.uuid().parse(value)
    const botIds = MobileBotIds.parse(confirmed)
    const phone = phones().find((item) => item.id === id || item.remote?.id === id)
    const grant = phone?.id === id ? phone : phone?.remote
    if (
      !phone ||
      !grant ||
      !grant.permissions?.includes('send') ||
      grant.permissions.includes('execute') ||
      (grant !== phone && !phone.permissions?.includes('execute')) ||
      grant.botIds.length !== botIds.length ||
      grant.botIds.some((botId, index) => botId !== botIds[index]) ||
      !grant.recipient ||
      grant.recipient !== recipient()?.id
    )
      throw new Error(strings().devices.mobile.executionChanged)
    const permissions: Permissions = [...grant.permissions, 'execute']
    if (phone.remote?.id === id) replace(phone, { ...phone, remote: { ...phone.remote, permissions } })
    else replace(phone, { ...phone, permissions })
    connections.disconnect(id)
    emit()
  }
  function grantRemotePermissions(value: unknown, confirmed: unknown) {
    const id = z.uuid().parse(value)
    const permissions = Permissions.parse(confirmed)
    const phone = phones().find((item) => item.remote?.id === id)
    const ordinary = phone?.permissions?.filter((item) => item !== 'execute')
    const sends = canSendToModel(permissions)
    if (
      !phone?.remote ||
      !permissions.length ||
      permissions.includes('execute') ||
      permissions.length !== ordinary?.length ||
      permissions.some((item) => !phone.permissions?.includes(item)) ||
      (sends && (!phone.recipient || phone.recipient !== recipient()?.id))
    )
      throw mismatch()
    if (phone.remote.permissions?.includes('execute')) permissions.push('execute')
    const remote = { ...phone.remote, permissions, recipient: sends ? phone.recipient : undefined }
    replace(phone, { ...phone, remote })
    connections.disconnect(id)
    emit()
  }
  function restrict(value: unknown, requested: unknown, selected?: unknown) {
    const id = z.uuid().parse(value)
    const permissions = Permissions.parse(requested)
    const phone = phones().find((item) => item.id === id || item.remote?.id === id)
    const previous = phone?.id === id ? phone : phone?.remote
    if (!phone || !previous || permissions.some((item) => !previous.permissions?.includes(item))) throw mismatch()
    const remote = phone.remote
    if (remote?.id === id) {
      const botIds = selected === undefined ? remote.botIds : MobileBotIds.parse(selected)
      if (botIds.some((bot) => !remote.botIds.includes(bot))) throw mismatch()
      replace(phone, { ...phone, remote: { ...remote, permissions, botIds } })
    } else {
      if (selected !== undefined) throw mismatch()
      const narrowed = remote && {
        ...remote,
        permissions: remote.permissions?.filter((permission) => permissions.includes(permission)),
      }
      replace(phone, { ...phone, permissions, ...(narrowed && { remote: narrowed }) })
      if (remote) connections.disconnect(remote.id)
    }
    connections.disconnect(id)
    emit()
  }
  function revoke(value: unknown) {
    const id = z.uuid().parse(value)
    const phone = phones().find((item) => item.id === id || item.remote?.id === id)
    if (!phone) return
    if (phone.id === id) {
      identity().update(phones().filter((item) => item !== phone))
      if (phone.remote) connections.disconnect(phone.remote.id, true)
    } else {
      replace(phone, { ...phone, remote: undefined })
    }
    if (tailscale?.phoneId === phone.id) cancel()
    connections.disconnect(id, true)
    emit()
  }
  async function setRemoteEnabled(value: unknown, requested: unknown) {
    const id = z.uuid().parse(value)
    const isEnabled = z.boolean().parse(requested)
    const expected = server
    const initial = phones().find((phone) => phone.remote?.id === id)
    if (!expected?.listening || !initial) throw mismatch()
    const host = isEnabled ? await tunnel.open() : undefined
    const phone = phones().find((item) => item.remote?.id === id)
    if (
      phone !== initial ||
      !phone.remote ||
      expected !== server ||
      !server.listening ||
      (isEnabled && host !== phone.remote.host)
    ) {
      emit()
      throw unavailable()
    }
    replace(phone, { ...phone, remote: { ...phone.remote, isEnabled } })
    if (!isEnabled) connections.disconnect(id)
    emit()
  }
  function close() {
    cancel('offline')
    tunnel.close(true)
    connections.close()
    server?.close()
    server?.closeAllConnections()
    server = undefined
  }
  async function setEnabled(value: unknown) {
    if (!z.boolean().parse(value)) {
      close()
      emit()
      return
    }
    if (server) return
    let listener: ReturnType<typeof createMobileServer> | undefined
    try {
      const selected = host()
      if (!selected) throw new Error(strings().devices.mobile.unavailable)
      address = selected
      const credentials = identity().issue(address)
      pin = credentials.pin
      certificate = credentials.cert
      const current = createMobileServer({
        host: address,
        port,
        ...credentials,
        pair,
        authenticated: connections.authenticated,
        action: connections.action,
      })
      listener = current
      server = current
      await new Promise<void>((resolve, reject) => {
        current.once('error', reject)
        current.once('close', resolve)
        current.listen(port, address, () => {
          if (current !== server) current.close()
          resolve()
        })
      })
      if (server === current && phones().some((phone) => phone.remote?.isEnabled)) {
        try {
          await tunnel.open()
        } catch {
          // An unavailable VPN must not prevent a paired phone from connecting on the LAN.
        }
      }
      if (server === current) emit()
    } catch {
      if (server === listener) close()
      throw new Error(strings().devices.mobile.unavailable)
    }
  }
  return {
    view,
    reportIfEnabled: () => {
      if (server?.listening) changed(view())
    },
    invite: () => issue(),
    inviteRemote,
    grantRemotePermissions,
    grantExecution,
    setRemoteEnabled,
    answer,
    revoke,
    restrict,
    close,
    setEnabled,
    certificate: () => certificate,
    cancel: () => {
      cancel()
      emit()
    },
  }
}
