import { randomBytes } from 'node:crypto'
import { mkdtempSync, rmSync } from 'node:fs'
import { request } from 'node:https'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { afterEach, expect, it, vi } from 'vitest'
import { createStore } from '../harness/store'
import { DATABASE_FILE, exportData, importData, moveData, resolveDataDir } from './dataDir'
import * as serverModule from './mobileServer'
import * as networkModule from './tailscale'
import { createMobileAccess } from './mobileAccess'
import { MobileFrame } from '../shared/mobile'
import { extraPermissions, type Permissions } from '../shared/mobileSession'
vi.mock('electron', () => ({
  safeStorage: {
    isEncryptionAvailable: () => true,
    encryptString: (text: string) => Buffer.from(text),
    decryptString: (data: Buffer) => data.toString(),
  },
}))

const host = '127.0.0.1'
const read = { versions: [1], capability: 'botNames' }
const bot = { id: 'chief', name: 'Chief' }
const port = 44318
const code = '418263'
const onMac = it.runIf(process.platform === 'darwin')
const folders: string[] = []
function home() {
  const folder = mkdtempSync(path.join(tmpdir(), 'nb-mobile-'))
  folders.push(folder)
  return folder
}
function desktop(
  directory = home(),
  listenPort = port,
  recipient = () => ({ label: 'example.org', id: 'a'.repeat(64) }),
  bots = [bot, { id: 'hidden', name: 'Private' }],
  messages: { seq: number; isUser: boolean; text: string }[] = [],
  address = host,
) {
  const changed = vi.fn()
  const access = createMobileAccess({
    home: directory,
    recipient,
    host: () => address,
    port: listenPort,
    session: {
      snapshot: (grant, allowed) => ({
        thread: (id) => ({
          id,
          messages,
          tasks: [],
          questions: [],
          reply: null,
          ...(grant && { profile: { shape: 'clover', color: '#123456', level: 3 } }),
        }),
        ...(grant && allowed && { groups: [{ kind: 'other', ids: [...allowed] }] }),
      }),
      act: () => ({ kind: 'accepted', ref: '1' }),
    },
    bots: () => bots,
    changed,
  })
  afterEachClose.push(access.close)
  return { ...access, changed }
}
const afterEachClose: (() => void)[] = []
afterEach(() => {
  for (const close of afterEachClose.splice(0)) close()
  vi.restoreAllMocks()
  for (const folder of folders.splice(0)) rmSync(folder, { recursive: true, force: true })
})
function post(
  url: string,
  body: unknown,
  token?: string,
  extra: Record<string, string> = {},
  target: { host?: string; port: number; ca: string } = { port, ca: certificate },
) {
  return new Promise<unknown>((resolve, reject) => {
    const headers: Record<string, string> = { 'Content-Type': 'application/json', ...extra }
    if (token) headers.Authorization = 'Bearer ' + token
    const call = request({ host, ...target, path: url, method: 'POST', headers }, (res) => {
      let text = ''
      res.setEncoding('utf8')
      res.on('data', (part: string) => {
        text += part
        if (text.includes('\n\n')) {
          resolve(JSON.parse(text.split('\n')[0].slice(6)))
          call.destroy()
        }
      })
      res.on('end', () => resolve(JSON.parse(text)))
    })
    call.on('error', reject)
    call.end(JSON.stringify(body))
  })
}
let certificate = ''
async function start(access: ReturnType<typeof desktop>) {
  await access.setEnabled(true)
  certificate = access.certificate()
  access.invite()
  return access.view().invitation?.split(' ').at(-1)
}
async function pair(access: ReturnType<typeof desktop>, invite: string | undefined, listenPort = port) {
  const reply = post(
    '/pair',
    { ...read, phone: 'iPhone', invite, code },
    undefined,
    {},
    { port: listenPort, ca: access.certificate() },
  )
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  const id = access.view().pending?.id
  access.answer(id, { code, botIds: ['chief'] })
  const result = MobileFrame.parse(await reply)
  if (result.kind !== 'grant') throw new Error('Expected grant')
  return result.token
}
onMac(
  'keeps browser calls and unapproved bots out, rotates the certificate without changing identity and revokes on disk',
  async () => {
    const directory = home()
    const access = desktop(directory)
    expect(access.view().isOn).toBe(false)
    const invite = await start(access)
    const pin = access.view().invitation?.split(' ')[2]
    const token = await pair(access, invite)
    expect(JSON.stringify(access.view())).not.toContain(token)
    expect(await post('/pair', { ...read, phone: 'iPhone', invite, code })).toMatchObject({ error: 'expired' })
    expect(await post('/bots', read, token)).toEqual({ kind: 'bots', protocol: 1, botNames: 1, seq: 0, bots: [bot] })
    expect(await post('/bots', { ...read, versions: [2] }, token)).toMatchObject({ error: 'upgrade' })
    expect(await post('/bots', { ...read, botIds: ['hidden'] }, token)).toMatchObject({ error: 'invalid' })
    for (const route of ['/api/session', '/api/pair', '/api/events', '/api/call/send']) {
      expect(await post(route, read, token)).toMatchObject({ error: 'invalid' })
    }
    expect(await post('/bots', read, randomBytes(32).toString('base64url'))).toMatchObject({ error: 'revoked' })
    access.close()
    const again = desktop(directory)
    await start(again)
    expect(again.view().invitation?.split(' ')[2]).toBe(pin)
    expect(await post('/bots', read, token)).toMatchObject({ bots: [bot] })
    again.revoke(again.view().phones[0].id)
    expect(await post('/bots', read, token)).toMatchObject({ error: 'revoked' })
  },
)
onMac('sends an initial snapshot on renderer reload only when access is enabled', async () => {
  const access = desktop()
  access.reportIfEnabled()
  expect(access.changed).not.toHaveBeenCalled()
  await access.setEnabled(true)
  access.changed.mockClear()
  access.reportIfEnabled()
  expect(access.changed).toHaveBeenCalledExactlyOnceWith(access.view())
  await access.setEnabled(false)
  access.changed.mockClear()
  access.reportIfEnabled()
  expect(access.changed).not.toHaveBeenCalled()
})

onMac('distinguishes an interrupted phone request from expiry until the next invitation', async () => {
  const access = desktop()
  const invite = await start(access)
  const client = request({
    host,
    port,
    ca: certificate,
    path: '/pair',
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
  })
  client.on('error', () => {})
  client.end(JSON.stringify({ ...read, phone: 'Test', code, invite }))
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  client.destroy()
  await vi.waitFor(() => expect(access.view().isInterrupted).toBe(true))
  expect(access.view()).toMatchObject({ invitation: null, pending: null, phones: [] })
  access.invite()
  expect(access.view().isInterrupted).toBeUndefined()
})

onMac('consumes an invitation even if the user denies the request or enters the wrong code', async () => {
  const access = desktop()
  const invite = await start(access)
  const body = { ...read, phone: 'Test', code, invite }
  const pending = post('/pair', body)
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  expect(await post('/pair', body)).toMatchObject({ error: 'expired' })
  expect(() => access.answer(access.view().pending?.id, { code: '000000', botIds: ['chief'] })).toThrow()
  expect(await pending).toMatchObject({ error: 'denied' })
  expect(access.view().phones).toEqual([])
  expect(await post('/pair', body)).toMatchObject({ error: 'expired' })
})
onMac('expires on deadline or after five failed attempts, and cancels in-flight approval', async () => {
  const access = desktop()
  const invite = await start(access)
  const body = { ...read, phone: 'Test', code, invite }
  for (let attempt = 0; attempt < 5; attempt++) {
    expect(await post('/pair', { ...body, invite: randomBytes(16).toString('base64url') })).toMatchObject({
      error: 'expired',
    })
  }
  expect(access.view().invitation).toBeNull()
  expect(await post('/pair', body)).toMatchObject({ error: 'expired' })
  const fresh = await start(access)
  const expiresAt = access.view().expiresAt
  expect(expiresAt).toBeGreaterThan(Date.now() + 119000)
  expect(expiresAt).toBeLessThanOrEqual(Date.now() + 120000)
  const pending = post('/pair', { ...body, invite: fresh })
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  const id = access.view().pending?.id
  expect(access.view().expiresAt).toEqual(expiresAt)
  access.cancel()
  expect(access.view().expiresAt).toBeUndefined()
  expect(await pending).toMatchObject({ error: 'denied' })
  expect(() => access.answer(id, { code, botIds: ['chief'] })).toThrow()
  const expired = await start(access)
  const now = vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 120001)
  try {
    expect(await post('/pair', { ...body, invite: expired })).toMatchObject({ error: 'expired' })
    expect(access.view().phones).toEqual([])
  } finally {
    now.mockRestore()
  }
})
onMac('keeps the Mac identity on import but never grants the old phone access to the new chief', async () => {
  const directory = home()
  const access = desktop(directory)
  const invite = await start(access)
  const pin = access.view().invitation?.split(' ')[2]
  const token = await pair(access, invite)
  access.close()
  const dataDir = resolveDataDir(directory)
  const store = createStore(path.join(dataDir, DATABASE_FILE))
  const backup = exportData(store, dataDir, home(), home())
  const moved = path.join(home(), 'moved')
  moveData(store, directory, dataDir, moved)
  const relocated = desktop(directory)
  await start(relocated)
  expect(await post('/bots', read, token)).toMatchObject({ bots: [bot] })
  relocated.close()
  importData(createStore(path.join(moved, DATABASE_FILE)), directory, moved, backup)
  const replacement = desktop(directory)
  await start(replacement)
  expect(replacement.view().invitation?.split(' ')[2]).toBe(pin)
  expect(await post('/bots', read, token)).toMatchObject({ error: 'revoked' })
})

onMac('only an authenticated phone can forget its grant', async () => {
  const access = desktop()
  const token = await pair(access, await start(access))
  expect(await post('/forget', read)).toMatchObject({ error: 'revoked' })
  expect(access.view().phones).toHaveLength(1)
  expect(await post('/forget', read, token)).toEqual({ kind: 'removed' })
  expect(access.view().phones).toEqual([])
  expect(await post('/bots', read, token)).toMatchObject({ error: 'revoked' })
})
onMac('turning off while opening cannot leave a listener behind', async () => {
  const access = desktop()
  const opening = access.setEnabled(true)
  await access.setEnabled(false)
  await opening
  expect(access.view().isOn).toBe(false)
  await start(access)
  expect(access.view().isOn).toBe(true)
})

onMac('rejects browser-originated requests, a foreign host and cookies even with a phone grant', async () => {
  const access = desktop()
  const token = await pair(access, await start(access))
  for (const header of ['Origin', 'Cookie']) {
    expect(await post('/bots', read, token, { [header]: 'browser.invalid' })).toMatchObject({ error: 'invalid' })
  }
  expect(await post('/bots', read, token, { Host: host + ':4317' })).toMatchObject({ error: 'invalid' })
})

onMac('requires explicit scopes and a current bot for every action and never upgrades an old grant', async () => {
  const access = desktop()
  const invite = await start(access)
  const token = await pair(access, invite)
  const request = { kind: 'send', botId: 'chief', operation: '0123456789abcdef0123456789abcdef', text: 'Hello' }
  expect(await post('/action', request, token)).toMatchObject({ error: 'denied' })
  expect(await post('/action', { ...request, kind: 'run_command' }, token)).toMatchObject({ error: 'invalid' })
  const modern = { ...read, versions: [2, 1] }
  expect(await post('/bots', modern, token)).toMatchObject({ kind: 'session', permissions: [], threads: [] })
  access.invite()
  const result = post('/pair', {
    ...modern,
    phone: 'iPhone',
    invite: access.view().invitation?.split(' ').at(-1),
    code,
  })
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  access.answer(access.view().pending?.id, { code, botIds: ['chief'], permissions: ['read', 'send'] })
  const grant = MobileFrame.parse(await result)
  if (grant.kind !== 'grant') throw new Error('Missing grant')
  expect(await post('/action', { ...request, botId: 'hidden' }, grant.token)).toMatchObject({ error: 'denied' })
  expect(await post('/action', { kind: 'stopTask', botId: 'chief', taskId: 'task' }, grant.token)).toMatchObject({
    error: 'denied',
  })
  expect(await post('/action', { ...request, kind: 'handoff' }, grant.token)).toMatchObject({ error: 'denied' })
  expect(
    await post('/action', { kind: 'lookup', operation: request.operation, botId: 'chief' }, grant.token),
  ).toMatchObject({ error: 'denied' })
  expect(await post('/action', request, grant.token)).toMatchObject({ kind: 'accepted' })
  expect(await post('/bots', read, grant.token)).toEqual({
    kind: 'bots',
    protocol: 1,
    botNames: 1,
    seq: 0,
    bots: [bot],
  })
  access.revoke(access.view().phones[1].id)
  expect(await post('/action', request, grant.token)).toMatchObject({ error: 'revoked' })
})

onMac('isolates two live computers with identical bot names across disconnect and revocation', async () => {
  const left = desktop()
  const right = desktop(home(), port + 1)
  const first = await pair(left, await start(left))
  const second = await pair(right, await start(right), port + 1)
  const list = (token: string) => post('/bots', read, token, {}, { port: port + 1, ca: right.certificate() })
  expect(await list(first)).toMatchObject({ error: 'revoked' })
  await left.setEnabled(false)
  expect(await list(second)).toMatchObject({ bots: [bot] })
  await start(left)
  left.revoke(left.view().phones[0].id)
  expect(await post('/bots', read, first)).toMatchObject({ error: 'revoked' })
  expect(await list(second)).toMatchObject({ bots: [bot] })
})

onMac('requires batch support to approve and stream more than eight readable bots', async () => {
  const bots = Array.from({ length: 10 }, (_, index) => ({ id: 'bot' + index, name: 'Bot ' + index }))
  const access = desktop(home(), port, undefined, bots)
  const approval = { code, botIds: bots.slice(1).map((bot) => bot.id), permissions: ['read', 'history'] }
  const old = { ...read, versions: [4, 3, 2, 1] }
  const latest = { ...read, versions: [5, 4, 3, 2, 1] }
  const invite = await start(access)
  const legacy = post('/pair', { ...old, invite, code, phone: 'Test' })
  await vi.waitFor(() => expect(access.view().pending?.canWork).toBe(true))
  expect(() => access.answer(access.view().pending?.id, approval)).toThrow()
  expect(await legacy).toMatchObject({ error: 'denied' })
  const pending = post('/pair', { ...latest, invite: await start(access), code, phone: 'Test' })
  await vi.waitFor(() => expect(access.view().pending?.canBatch).toBe(true))
  access.answer(access.view().pending?.id, approval)
  const grant = MobileFrame.parse(await pending)
  if (grant.kind !== 'grant') throw new Error('Missing grant')
  expect(await post('/bots', old, grant.token)).toMatchObject({ error: 'upgrade' })
  expect(await post('/bots', latest, grant.token)).toMatchObject({
    kind: 'session',
    protocol: 5,
    batch: { offset: 0, total: 9 },
    bots: bots.slice(1, 9),
  })
  const grouped = { ...read, versions: [6, ...latest.versions] }
  expect(await post('/bots', grouped, grant.token)).toMatchObject({
    protocol: 6,
    groups: [{ kind: 'other', ids: approval.botIds }],
  })
  access.restrict(access.view().phones[0].id, ['read'])
  const withoutHistory = await post('/bots', grouped, grant.token)
  expect(withoutHistory).toMatchObject({ protocol: 5 })
  expect(withoutHistory).not.toHaveProperty('groups')
  access.restrict(access.view().phones[0].id, [])
  expect(await post('/bots', old, grant.token)).toMatchObject({ bots: bots.slice(1), permissions: [], threads: [] })
})

onMac('requires the exact v4 scopes even with a valid token, including both sides of a handoff', async () => {
  const access = desktop()
  const invite = await start(access)
  const pending = post('/pair', { ...read, versions: [4, 3, 2, 1], invite, code, phone: 'Test' })
  await vi.waitFor(() => expect(access.view().pending?.canWork).toBe(true))
  access.answer(access.view().pending?.id, {
    code,
    botIds: ['chief'],
    permissions: ['read', 'history', 'core', 'send', 'team', 'reports', 'handoff'],
  })
  const grant = MobileFrame.parse(await pending)
  if (grant.kind !== 'grant') throw new Error('Missing grant')
  expect(await post('/bots', { ...read, versions: [4, 3, 2, 1] }, grant.token)).toMatchObject({ protocol: 4 })
  expect(await post('/bots', { ...read, versions: [3, 2, 1] }, grant.token)).toMatchObject({
    protocol: 3,
    permissions: ['read', 'send', 'handoff'],
  })
  const report = {
    kind: 'handoff',
    botId: 'chief',
    operation: '0123456789abcdef0123456789abcdef',
    text: 'Draft report',
    work: { files: [] },
  }
  const inspect = { kind: 'inspect', section: 'history', botId: 'chief' }
  for (const action of [report, inspect])
    expect(await post('/action', action, grant.token)).toMatchObject({ kind: 'accepted' })
  for (const action of [
    { ...report, origin: 'hidden' },
    { ...report, work: { files: ['doc'] } },
    { ...report, work: { files: [], search: { query: 'test', destination: 'unknown' } } },
    { ...inspect, section: 'file', id: 'doc' },
    { ...inspect, section: 'versions', id: 'doc' },
    { ...inspect, section: 'app', id: 'app' },
    { ...inspect, section: 'web' },
    { ...inspect, section: 'routines' },
    { kind: 'toggle', botId: 'chief', id: 'routine', enabled: true },
    { kind: 'amend', botId: 'chief', taskId: 'work', revision: 0, change: 'amend' },
  ])
    expect(await post('/action', action, grant.token)).toMatchObject({ error: 'denied' })
  const id = access.view().phones[0].id
  access.restrict(id, ['read'])
  expect(() => access.restrict(id, ['read', 'history'])).toThrow()
  expect(await post('/action', inspect, grant.token)).toMatchObject({ error: 'denied' })
})

onMac('hides the recipient after the last permission to send to it is withdrawn', async () => {
  const access = desktop()
  const invite = await start(access)
  const latest = { ...read, versions: [6, 5, 4, 3, 2, 1] }
  const pending = post('/pair', { ...latest, invite, code, phone: 'Test' })
  await vi.waitFor(() => expect(access.view().pending?.canHandoff).toBe(true))
  access.answer(access.view().pending?.id, { code, botIds: ['chief'], permissions: ['read', 'send', 'handoff'] })
  const grant = MobileFrame.parse(await pending)
  if (grant.kind !== 'grant') throw new Error('Missing grant')
  const id = access.view().phones[0].id
  access.restrict(id, ['read', 'handoff'])
  expect(await post('/bots', latest, grant.token)).toMatchObject({ recipient: 'example.org' })
  access.restrict(id, ['read'])
  expect(await post('/bots', latest, grant.token)).toMatchObject({ recipient: null })
  access.restrict(id, [])
  expect(await post('/bots', latest, grant.token)).toMatchObject({ recipient: null, permissions: [], threads: [] })
})

onMac('negotiates handoff separately and keeps protocol two clients compatible', async () => {
  let id = 'a'.repeat(64)
  const access = desktop(home(), port, () => ({ label: 'example.org', id }))
  const invite = await start(access)
  const latest = { ...read, versions: [3, 2, 1] }
  const pending = post('/pair', { ...latest, invite, code, phone: 'Test' })
  await vi.waitFor(() => expect(access.view().pending?.canHandoff).toBe(true))
  access.answer(access.view().pending?.id, { code, botIds: ['chief'], permissions: ['read', 'handoff'] })
  const grant = MobileFrame.parse(await pending)
  if (grant.kind !== 'grant') throw new Error('Missing grant')
  expect(await post('/bots', { ...read, versions: [2, 1] }, grant.token)).toMatchObject({
    protocol: 2,
    permissions: ['read'],
  })
  expect(await post('/bots', latest, grant.token)).toMatchObject({ protocol: 3, permissions: ['read', 'handoff'] })
  const request = { kind: 'handoff', botId: 'chief', operation: '0123456789abcdef0123456789abcdef', text: 'Hello' }
  expect(await post('/action', request, grant.token)).toMatchObject({ kind: 'accepted' })
  id = 'b'.repeat(64)
  expect(await post('/action', request, grant.token)).toMatchObject({ error: 'denied' })
  expect(await post('/bots', latest, grant.token)).toMatchObject({ recipient: null })
  expect(await post('/action', { ...request, kind: 'send' }, grant.token)).toMatchObject({ error: 'denied' })
})

onMac(
  'continues sending heartbeats after two large batches on the same phone connection',
  async () => {
    const bots = Array.from({ length: 10 }, (_, index) => ({ id: 'bot' + index, name: 'Bot ' + index }))
    const messages = Array.from({ length: 16 }, (_, index) => ({
      seq: index + 1,
      isUser: false,
      text: '好'.repeat(1000),
    }))
    const access = desktop(home(), port, undefined, bots, messages)
    const latest = { ...read, versions: [5, 4, 3, 2, 1] }
    const result = post('/pair', { ...latest, invite: await start(access), code, phone: 'Android' })
    await vi.waitFor(() => expect(access.view().pending?.canBatch).toBe(true))
    access.answer(access.view().pending?.id, { code, botIds: bots.map((bot) => bot.id), permissions: ['read'] })
    const grant = MobileFrame.parse(await result)
    if (grant.kind !== 'grant') throw new Error('Missing grant')
    const response = Promise.withResolvers<string>()
    const call = request(
      {
        host,
        port,
        ca: certificate,
        path: '/bots',
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + grant.token },
      },
      (res) => {
        let body = ''
        res.setEncoding('utf8')
        res.on('data', (chunk: string) => {
          body += chunk
          if (body.includes(': alive\n\n')) response.resolve(body)
        })
        res.on('close', () => response.reject(new Error('The stream closed before its first heartbeat')))
      },
    )
    call.on('error', response.reject)
    call.setTimeout(4000, () => call.destroy(new Error('Missing heartbeat after large phone update')))
    call.end(JSON.stringify(latest))
    try {
      const stream = await response.promise
      expect(stream.split('data: ')).toHaveLength(3)
      expect(Buffer.byteLength(stream)).toBeGreaterThan(450000)
    } finally {
      call.destroy()
    }
  },
  6000,
)

const modernRead = { ...read, versions: [6, 5, 4, 3, 2, 1] }
const allPermissions: Permissions = ['read', 'send', 'stopReply', 'stopTask', 'decide', 'handoff', ...extraPermissions]
async function remoteFixture(
  localPermissions: Permissions = ['read', 'send', 'history'],
  recipient?: () => { label: string; id: string },
) {
  const directory = home()
  const access = desktop(directory, port, recipient, undefined, undefined, '::1')
  const peers = new Set([host])
  const network = vi.spyOn(networkModule, 'tailscaleNetwork').mockResolvedValue({ host, peers })
  const listeners = vi.spyOn(serverModule, 'createMobileServer')
  const nonce = await start(access)
  const local = { host: '::1', port, ca: access.certificate() }
  const pending = post('/pair', { ...modernRead, phone: 'iPhone', invite: nonce, code }, undefined, {}, local)
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  access.answer(access.view().pending?.id, { code, botIds: ['chief'], permissions: localPermissions })
  const frame = MobileFrame.parse(await pending)
  if (frame.kind !== 'grant') throw new Error('No local grant')
  const phone = access.view().phones[0]
  const inviteRemote = async () => {
    await access.inviteRemote(phone.id)
    const invitation = access.view().invitation?.split(' ')
    expect(invitation?.slice(0, 2)).toEqual(['NBT1', host])
    return { ...modernRead, phone: 'iPhone', code, invite: invitation?.at(-1), tailscaleHost: host }
  }
  const grantRemote = async (permissions: Permissions = ['read', 'send']) => {
    const body = await inviteRemote()
    const result = post('/pair', body, frame.token, {}, local)
    await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
    access.answer(access.view().pending?.id, { code, botIds: ['chief'], permissions })
    const reply = MobileFrame.parse(await result)
    if (reply.kind !== 'grant') throw new Error('No remote grant')
    const remote = access.view().phones[0].remote
    if (!remote) throw new Error('Remote permission missing')
    return { token: reply.token, id: remote.id }
  }
  const address = () => ({
    port,
    ca: listeners.mock.calls.findLast(([options]) => options.host === host)?.[0].cert ?? '',
  })
  return {
    access,
    local,
    network,
    peers,
    phone,
    localToken: frame.token,
    inviteRemote,
    grantRemote,
    address,
    directory,
  }
}
onMac('requires the intended LAN credential and the invited Tailscale host before approval', async () => {
  const { access, local, localToken, inviteRemote } = await remoteFixture()
  const body = await inviteRemote()
  const invalid: [string, string | undefined][] = [
    [host, undefined],
    [host, randomBytes(32).toString('base64url')],
    ['100.99.2.3', localToken],
  ]
  for (const [target, token] of invalid) {
    expect(await post('/pair', { ...body, tailscaleHost: target }, token, {}, local)).toMatchObject({ kind: 'error' })
    expect(access.view().pending).toBeNull()
  }
  const pending = post('/pair', body, localToken, {}, local)
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  expect(() => access.answer(access.view().pending?.id, { code, botIds: ['hidden'], permissions: ['read'] })).toThrow()
  expect(await pending).toMatchObject({ error: 'denied' })
  expect(access.view().phones[0].remote).toBeUndefined()
})
onMac(
  'never accepts LAN credentials on Tailscale or Tailscale credentials on LAN, and restricts independently',
  async () => {
    const { access, local, phone, localToken, grantRemote, address } = await remoteFixture()
    const { token, id } = await grantRemote()
    const readRemote = (key = token) => post('/bots', modernRead, key, {}, address())
    expect(await readRemote()).toMatchObject({ grant: id, permissions: ['read', 'send'], bots: [bot] })
    expect(await readRemote(localToken)).toMatchObject({ error: 'revoked' })
    expect(await post('/bots', modernRead, token, {}, local)).toMatchObject({ error: 'revoked' })
    expect(
      await post(
        '/pair',
        { ...modernRead, invite: randomBytes(16).toString('base64url'), phone: 'test', code },
        localToken,
        {},
        address(),
      ),
    ).toMatchObject({ kind: 'error' })
    expect(JSON.stringify(access.view())).not.toContain(token)
    expect(() => access.restrict(id, ['read'], ['hidden'])).toThrow()
    access.restrict(phone.id, ['read'])
    expect(await readRemote()).toMatchObject({ permissions: ['read'] })
    expect(() => access.restrict(id, ['read', 'send'])).toThrow()
    access.restrict(id, [])
    expect(await readRemote()).toMatchObject({ permissions: [], threads: [] })
    access.revoke(id)
    expect(access.view().phones[0].remote).toBeUndefined()
    expect(await post('/bots', modernRead, localToken, {}, local)).toMatchObject({ permissions: ['read'] })
  },
)
onMac('allows every locally approved scope in a new remote invitation and enforces subsequent reductions', async () => {
  const { grantRemote, access, phone, address } = await remoteFixture(allPermissions)
  const { id, token } = await grantRemote(allPermissions)
  const remote = () => post('/bots', modernRead, token, {}, address())
  expect(await remote()).toMatchObject({
    protocol: 6,
    permissions: allPermissions,
    groups: [{ kind: 'other', ids: ['chief'] }],
    threads: [{ id: 'chief', profile: { shape: 'clover', level: 3 } }],
  })
  const act = (request: object) => post('/action', request, token, {}, address())
  const inspect = { kind: 'inspect', botId: 'chief', section: 'history' }
  const handoff = { ...send, kind: 'handoff', origin: 'chief', work: { files: ['document'] } }
  for (const request of [inspect, handoff, { kind: 'stopTask', botId: 'chief', taskId: 'task' }])
    expect(await act(request)).toMatchObject({ kind: 'accepted' })
  expect(await act({ ...handoff, origin: 'hidden' })).toMatchObject({ error: 'denied' })
  access.restrict(phone.id, ['read', 'send'])
  expect(await remote()).toMatchObject({ protocol: 5, permissions: ['read', 'send'] })
  expect(await remote()).not.toHaveProperty('groups')
  expect(await remote()).not.toHaveProperty('threads.0.profile')
  expect(await act(inspect)).toMatchObject({ error: 'denied' })
  expect(await act(handoff)).toMatchObject({ error: 'denied' })
  expect(() => access.grantRemotePermissions(id, allPermissions)).toThrow()
})

onMac('applies the current local permissions to just the confirmed remote grant without replacing it', async () => {
  const { grantRemote, access, phone, address, directory } = await remoteFixture(allPermissions)
  const { id, token } = await grantRemote([])
  const remote = () => post('/bots', modernRead, token, {}, address())
  expect(await remote()).toMatchObject({ grant: id, permissions: [], recipient: null })
  expect(() => access.grantRemotePermissions(phone.id, allPermissions)).toThrow()
  expect(() => access.grantRemotePermissions(id, ['read'])).toThrow()
  expect(() => access.restrict(id, allPermissions)).toThrow()
  access.grantRemotePermissions(id, allPermissions)
  expect(await remote()).toMatchObject({
    grant: id,
    permissions: allPermissions,
    recipient: 'example.org',
    bots: [bot],
  })
  access.close()
  const next = desktop(directory, port, undefined, undefined, undefined, '::1')
  await next.setEnabled(true)
  expect(await remote()).toMatchObject({ grant: id, permissions: allPermissions })
  next.revoke(id)
  expect(() => next.grantRemotePermissions(id, allPermissions)).toThrow()
})

onMac('requires the original recipient before expanding remote handoff permissions', async () => {
  let current = 'a'
  const permissions: Permissions = ['read', 'handoff']
  const { access, grantRemote } = await remoteFixture(permissions, () => ({ label: 'model', id: current.repeat(64) }))
  const { id } = await grantRemote(['read'])
  current = 'b'
  expect(() => access.grantRemotePermissions(id, permissions)).toThrow()
  expect(access.view().phones[0].remote?.permissions).toEqual(['read'])
  current = 'a'
  access.grantRemotePermissions(id, permissions)
  expect(access.view().phones[0].remote?.permissions).toEqual(permissions)
})

onMac('keeps a remote grant paused across restart and invalidates it with its parent', async () => {
  const { access, localToken, phone, grantRemote, directory, address } = await remoteFixture()
  const { id, token } = await grantRemote()
  await access.setRemoteEnabled(id, false)
  access.close()
  const next = desktop(directory, port, undefined, undefined, undefined, '::1')
  await next.setEnabled(true)
  expect(next.view().phones[0].remote?.isEnabled).toBe(false)
  await next.setRemoteEnabled(id, true)
  expect(await post('/bots', modernRead, token, {}, address())).toMatchObject({ grant: id })
  next.revoke(phone.id)
  expect(next.view().phones).toEqual([])
  expect(await post('/bots', modernRead, localToken, {}, { host: '::1', port, ca: next.certificate() })).toMatchObject({
    error: 'revoked',
  })
})
onMac('refuses a remote invitation while Tailscale is stopped without affecting LAN', async () => {
  const { network, access, phone, localToken, local } = await remoteFixture()
  network.mockResolvedValue(undefined)
  await expect(access.inviteRemote(phone.id)).rejects.toThrow()
  expect(access.view().invitation).toBeNull()
  expect(await post('/bots', modernRead, localToken, {}, local)).toMatchObject({ grant: phone.id })
})

const send = { kind: 'send', botId: 'chief', operation: '0123456789abcdef0123456789abcdef', text: 'Hello' }
const desktopRead = { ...read, versions: [7, ...modernRead.versions] }
onMac('authorizes desktop messages separately for LAN and Tailscale and removes both with the LAN grant', async () => {
  const { access, phone, local, localToken, grantRemote, address } = await remoteFixture(allPermissions)
  const { id, token } = await grantRemote()
  const act = (remote = false, body: object = send) =>
    post('/action', { ...body, desktop: true }, remote ? token : localToken, {}, remote ? address() : local)
  const remote = () => post('/bots', desktopRead, token, {}, address())
  const permissions: Permissions = [...allPermissions, 'execute']
  const answer = { ...send, kind: 'answer', seq: 3, at: 100 }
  expect(await act()).toMatchObject({ error: 'denied' })
  expect(await act(false, answer)).toMatchObject({ error: 'denied' })
  expect(() => access.grantExecution(id, phone.botIds)).toThrow()
  expect(() => access.restrict(phone.id, permissions)).toThrow()
  expect(() => access.grantExecution(phone.id, ['hidden'])).toThrow()
  access.grantExecution(phone.id, phone.botIds)
  expect(await act()).toMatchObject({ kind: 'accepted' })
  expect(await act(false, answer)).toMatchObject({ kind: 'accepted' })
  expect(await act(false, { ...send, botId: 'hidden' })).toMatchObject({ error: 'denied' })
  expect(await post('/bots', desktopRead, localToken, {}, local)).toMatchObject({ protocol: 7, permissions })
  expect(await post('/bots', modernRead, localToken, {}, local)).toMatchObject({
    protocol: 6,
    permissions: allPermissions,
  })
  expect(() => access.grantRemotePermissions(id, permissions)).toThrow()
  access.grantRemotePermissions(id, allPermissions)
  expect(await act(true)).toMatchObject({ error: 'denied' })
  access.grantExecution(id, phone.botIds)
  expect(await act(true)).toMatchObject({ kind: 'accepted' })
  expect(await remote()).toMatchObject({ protocol: 7, permissions })
  access.restrict(id, ['read', 'send', 'execute'])
  const limited = await remote()
  expect(limited).toMatchObject({ protocol: 7, permissions: ['read', 'send', 'execute'] })
  expect(limited).not.toHaveProperty('groups')
  expect(await act(true, answer)).toMatchObject({ error: 'denied' })
  expect(await act(true, { ...send, taskQuote: 'old' })).toMatchObject({ error: 'denied' })
  expect(await act(true)).toMatchObject({ kind: 'accepted' })
  access.grantRemotePermissions(id, allPermissions)
  expect(await remote()).toMatchObject({ permissions })
  access.restrict(phone.id, allPermissions)
  expect(await act(true)).toMatchObject({ error: 'denied' })
  expect(await act()).toMatchObject({ error: 'denied' })
  expect(await post('/action', send, localToken, {}, local)).toMatchObject({ kind: 'accepted' })
})

onMac('requires the current main model and send access when granting and using desktop execution', async () => {
  let current = 'a'
  const { access, phone, localToken, local, grantRemote } = await remoteFixture(['read', 'send'], () => ({
    label: 'example.org',
    id: current.repeat(64),
  }))
  const { id } = await grantRemote(['read'])
  current = 'b'
  expect(() => access.grantExecution(phone.id, phone.botIds)).toThrow()
  current = 'a'
  access.grantExecution(phone.id, phone.botIds)
  expect(() => access.grantExecution(id, phone.botIds)).toThrow()
  current = 'b'
  expect(await post('/action', { ...send, desktop: true }, localToken, {}, local)).toMatchObject({ error: 'denied' })
  access.restrict(phone.id, ['read'])
  expect(access.view().phones[0].permissions).toEqual(['read'])
  current = 'a'
  expect(() => access.grantExecution(phone.id, phone.botIds)).toThrow()
})

onMac('persists independently confirmed execution and rejects stale remote confirmations', async () => {
  const { access, phone, grantRemote, directory, localToken, local, inviteRemote } = await remoteFixture()
  access.grantExecution(phone.id, phone.botIds)
  const pending = post('/pair', { ...(await inviteRemote()), ...desktopRead }, localToken, {}, local)
  await vi.waitFor(() => expect(access.view().pending).not.toBeNull())
  expect(() =>
    access.answer(access.view().pending?.id, {
      code,
      botIds: phone.botIds,
      permissions: ['read', 'send', 'execute'],
    }),
  ).toThrow()
  access.cancel()
  expect(await pending).toMatchObject({ error: 'denied' })
  const previous = await grantRemote()
  const { id } = await grantRemote()
  expect(() => access.grantExecution(previous.id, phone.botIds)).toThrow()
  access.grantExecution(id, phone.botIds)
  access.close()
  const next = desktop(directory)
  expect(next.view().phones[0].permissions).toContain('execute')
  expect(next.view().phones[0].remote?.permissions).toContain('execute')
})

onMac(
  'replaces the remote credential, limits actions and confirms remote removal before closing its listener',
  async () => {
    const { grantRemote, access, address } = await remoteFixture()
    const prior = await grantRemote()
    const { token } = await grantRemote()
    expect(await post('/action', send, prior.token, {}, address())).toMatchObject({ error: 'revoked' })
    expect(await post('/action', send, token, {}, address())).toMatchObject({ kind: 'accepted' })
    expect(
      await post('/action', { kind: 'stopTask', botId: 'chief', taskId: 'task' }, token, {}, address()),
    ).toMatchObject({ error: 'denied' })
    expect(await post('/forget', modernRead, token, {}, address())).toEqual({ kind: 'removed' })
    expect(access.view().phones[0].remote).toBeUndefined()
  },
)
onMac('checks the network map again after the last byte arrives', async () => {
  const { peers, grantRemote, address } = await remoteFixture()
  const { token } = await grantRemote()
  const check = vi.spyOn(peers, 'has')
  const data = JSON.stringify(send)
  const call = request({
    host,
    ...address(),
    path: '/action',
    method: 'POST',
    headers: {
      Authorization: 'Bearer ' + token,
      'Content-Type': 'application/json',
      'Content-Length': Buffer.byteLength(data),
    },
  })
  const status = new Promise<number | undefined>((resolve, reject) => {
    call.on('error', reject)
    call.on('response', (response) => {
      response.resume()
      resolve(response.statusCode)
    })
  })
  call.write(data.slice(0, -1))
  await vi.waitFor(() => expect(check).toHaveBeenCalledWith(host))
  peers.clear()
  call.end(data.slice(-1))
  expect(await status).toBe(503)
  expect(await post('/bots', modernRead, token, {}, address())).toMatchObject({ error: 'invalid' })
})
onMac('distinguishes network loss from pause, and a late retry cannot undo a user pause', async () => {
  const { access, network, grantRemote } = await remoteFixture()
  const { id } = await grantRemote()
  await access.setEnabled(false)
  network.mockResolvedValueOnce(undefined)
  await access.setEnabled(true)
  expect(access.view().phones[0].remote).toMatchObject({ isEnabled: true, isAvailable: false })
  const retry = access.setRemoteEnabled(id, true)
  await access.setRemoteEnabled(id, false)
  await expect(retry).rejects.toThrow()
  expect(access.view().phones[0].remote).toMatchObject({ isEnabled: false, isAvailable: false })
})
