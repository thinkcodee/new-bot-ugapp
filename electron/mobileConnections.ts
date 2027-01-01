import { isExtra } from '../shared/mobileSession'
import type { Permissions, MobileSession, MobileAction, MobileGroup, SharedThread } from '../shared/mobileSession'
import { createHash } from 'node:crypto'
import type { ServerResponse } from 'node:http'
import { setImmediate } from 'node:timers/promises'
import {
  canSendToModel,
  MAX_MOBILE_THREADS,
  type MobileFrame,
  type MobileGrant,
  type MobileView,
} from '../shared/mobile'
import { rejectMobile } from './mobileServer'
import { mobileSnapshot } from './mobileSnapshot'

interface Options {
  bots: () => MobileView['bots']
  recipient: () => { label: string; id: string } | null
  session: MobileSession
  emit: () => void
  revoke: (id: string) => void
  phones: () => MobileGrant[]
}
const REFRESH_MS = 5000
export const digest = (token: string) => createHash('sha256').update(token).digest('hex')

export function createMobileConnections({ bots, recipient, session, emit, revoke, phones }: Options) {
  const streams = new Map<string, ServerResponse>()
  function find(token: string, remoteHost?: string) {
    const hash = digest(token)
    for (const phone of phones()) {
      if (!remoteHost && phone.digest === hash) return phone
      const remote = phone.remote
      if (remoteHost && remote?.host === remoteHost && remote.digest === hash) return remote
    }
    return undefined
  }
  function disconnect(id: string, revoked = false) {
    const stream = streams.get(id)
    streams.delete(id)
    if (revoked) stream?.end('data: ' + JSON.stringify({ kind: 'error', error: 'revoked' }) + '\n\n')
    else stream?.end()
  }
  function close() {
    for (const stream of streams.values()) stream.end()
    streams.clear()
  }
  function action(token: string, request: MobileAction, response: ServerResponse, remoteHost?: string) {
    const phone = find(token, remoteHost)
    if (!phone) return rejectMobile(response, 'revoked')
    if ('isEnabled' in phone && !phone.isEnabled) return rejectMobile(response, 'offline')
    const permissions = phone.permissions ?? []
    if (
      !permissions.includes('read') ||
      !allows(permissions, request) ||
      ('text' in request && (!phone.recipient || phone.recipient !== recipient()?.id)) ||
      (request.kind === 'handoff' &&
        request.origin !== undefined &&
        (!permissions.includes('team') ||
          !phone.botIds.includes(request.origin) ||
          !bots().some((bot) => bot.id === request.origin))) ||
      (request.kind === 'weekly' && (!phone.recipient || phone.recipient !== recipient()?.id)) ||
      !phone.botIds.includes(request.botId) ||
      !bots().some((bot) => bot.id === request.botId)
    )
      return rejectMobile(response, 'denied')
    try {
      reply(response, session.act(phone.id, request))
    } catch {
      rejectMobile(response, 'denied')
    }
  }
  function authenticated(
    token: string,
    isRemoval: boolean,
    versions: number[],
    response: ServerResponse,
    remoteHost?: string,
  ) {
    const phone = find(token, remoteHost)
    if (!phone) return rejectMobile(response, 'revoked')
    if ('isEnabled' in phone && !phone.isEnabled) return rejectMobile(response, 'offline')
    if (!versions.includes(1)) return rejectMobile(response, 'upgrade')
    if (isRemoval) {
      revoke(phone.id)
      return reply(response, { kind: 'removed' })
    }
    const { id, botIds, recipient: approved } = phone
    const modern = versions.includes(2)
    const canRead = modern && phone.permissions?.includes('read')
    const protocol = sessionProtocol(versions, phone.permissions ?? [])
    if (canRead && botIds.length > MAX_MOBILE_THREADS && protocol < 5) return rejectMobile(response, 'upgrade')
    const permissions = (phone.permissions ?? []).filter((item) => {
      if (item === 'execute') return protocol >= 7
      return protocol >= 4 || (!isExtra(item) && (protocol === 3 || item !== 'handoff'))
    })
    const allowed = new Set(botIds)
    streams.get(id)?.end()
    streams.set(id, response)
    response.writeHead(200, { 'Content-Type': 'text/event-stream', Connection: 'close' })
    let seq = 0
    let lastDigest = ''
    function write(line: string) {
      return new Promise<void>((resolve, reject) => {
        response.write(line, (error) => (error ? reject(error) : resolve()))
      })
    }
    const isCurrent = () => streams.get(id) === response && !response.destroyed && !response.writableEnded
    const roster = () => bots().filter((bot) => allowed.has(bot.id))
    async function refresh() {
      const visible = roster()
      const threads: SharedThread[] = []
      const names = JSON.stringify(visible)
      const contents = createHash('sha256').update(names)
      let groups: MobileGroup[] | undefined
      if (canRead) {
        const snapshot = session.snapshot(
          permissions.includes('history') ? id : undefined,
          protocol >= 6 ? allowed : undefined,
        )
        groups = snapshot.groups
        if (groups) contents.update(JSON.stringify(groups))
        for (const bot of visible) {
          if (threads.length && threads.length % MAX_MOBILE_THREADS === 0) {
            await setImmediate()
            if (!isCurrent()) return
          }
          const thread = snapshot.thread(bot.id)
          threads.push(thread)
          contents.update(JSON.stringify(thread))
        }
        if (visible.length > MAX_MOBILE_THREADS && JSON.stringify(roster()) !== names) return
      }
      const current = approved && canSendToModel(permissions) ? recipient() : null
      const target = current && current.id === approved ? current.label : null
      const nextDigest = contents.update(JSON.stringify(target)).digest('hex')
      if (nextDigest === lastDigest) {
        await write(': alive\n\n')
        return
      }
      const lines = mobileSnapshot(
        modern
          ? {
              kind: 'session',
              protocol,
              seq,
              grant: id,
              permissions,
              bots: visible,
              ...(groups && { groups }),
              threads,
              ...(protocol >= 3 && { recipient: target }),
            }
          : { kind: 'bots', seq, protocol: 1, botNames: 1, bots: visible },
      )
      for (const line of lines) {
        if (!isCurrent()) return
        await write(line)
      }
      lastDigest = nextDigest
      seq++
    }
    let isPublishing = false
    async function publish() {
      if (isPublishing || !isCurrent()) return
      isPublishing = true
      try {
        await refresh()
      } catch {
        if (isCurrent()) response.destroy()
      } finally {
        isPublishing = false
      }
    }
    const timer = setInterval(publish, modern && permissions.length ? 1500 : REFRESH_MS)
    response.once('close', () => {
      clearInterval(timer)
      if (streams.get(id) === response) {
        streams.delete(id)
        emit()
      }
    })
    void publish()
    emit()
  }

  return { action, authenticated, disconnect, close, online: (id: string) => streams.has(id) }
}
export function reply(response: ServerResponse, frame: MobileFrame) {
  response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(frame))
}

function sessionProtocol(versions: number[], permissions: Permissions) {
  if (permissions.includes('read') && versions.includes(5)) {
    if (versions.includes(7)) return 7
    if (versions.includes(6) && permissions.includes('history')) return 6
    return 5
  }
  if (versions.includes(4)) return 4
  if (versions.includes(3)) return 3
  return 2
}

export function canRepeatReport(phones: MobileGrant[], grant: string, botId: string, recipient?: string) {
  if (!recipient) return false
  return phones.some((phone) => {
    const access = phone.id === grant ? phone : phone.remote
    return Boolean(
      access?.id === grant &&
        (!('isEnabled' in access) || access.isEnabled) &&
        access.botIds.includes(botId) &&
        access.recipient === recipient &&
        hasWeeklyPermissions(access.permissions ?? []),
    )
  })
}

function hasWeeklyPermissions(permissions: Permissions) {
  return (
    permissions.includes('read') &&
    permissions.includes('routines') &&
    permissions.includes('core') &&
    permissions.includes('materials') &&
    permissions.includes('reports') &&
    permissions.includes('handoff')
  )
}

function allows(permissions: Permissions, action: MobileAction) {
  if ('desktop' in action && action.desktop && !permissions.includes('execute')) return false
  switch (action.kind) {
    case 'inspect': {
      const section = action.section
      if (section === 'source')
        return permissions.includes('history') && permissions.includes('materials') && permissions.includes('core')
      if (section === 'task' || section === 'tasks' || section === 'message' || section === 'questions')
        return permissions.includes('history')
      if (section === 'file' || section === 'app' || section === 'versions') return permissions.includes('materials')
      return permissions.includes(section)
    }
    case 'amend':
      return permissions.includes('amend')
    case 'weekly':
      return hasWeeklyPermissions(permissions)
    case 'toggle':
      return permissions.includes('routines')
    case 'handoff':
      return (
        permissions.includes('handoff') &&
        (!action.work ||
          (permissions.includes('reports') &&
            (!action.work.search || permissions.includes('web')) &&
            permissions.includes('core') &&
            (!action.work.files.length || permissions.includes('materials'))))
      )
    case 'lookup':
      return permissions.includes('handoff')
    case 'restore':
      return permissions.includes('decide') && permissions.includes('history')
    case 'ignore':
      return permissions.includes('decide')
    case 'answer':
      return (
        permissions.includes('decide') &&
        permissions.includes('send') &&
        (!action.free || permissions.includes('history'))
      )
    case 'send':
      return (
        permissions.includes('send') &&
        (!(action.historical || action.taskQuote) || permissions.includes('history')) &&
        (!action.useDuty || permissions.includes('core'))
      )
    case 'stopReply':
    case 'stopTask':
      return permissions.includes(action.kind)
    default:
      return action satisfies never
  }
}
