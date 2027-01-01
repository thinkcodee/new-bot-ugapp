import { strings } from '../shared/strings'
import { createMobileServer } from './mobileServer'
import { tailscaleNetwork } from './tailscale'
import type { createMobileConnections } from './mobileConnections'
import type { mobileIdentity } from './mobileIdentity'

interface Options {
  port: number
  identity: () => ReturnType<typeof mobileIdentity>
  connections: ReturnType<typeof createMobileConnections>
  offline: () => void
}

export function createMobileTunnel({ port, identity, connections, offline }: Options) {
  let listener: ReturnType<typeof createMobileServer> | undefined
  let connected: Awaited<ReturnType<typeof tailscaleNetwork>>
  let refresh: NodeJS.Timeout | undefined
  let generation = 0
  let opening: Promise<string> | undefined
  function close(force = false) {
    generation++
    opening = undefined
    clearTimeout(refresh)
    connected = undefined
    listener?.close()
    if (force) listener?.closeAllConnections()
    listener = undefined
  }
  function monitor(current: number) {
    refresh = setTimeout(async () => {
      const network = await tailscaleNetwork()
      if (generation !== current) return
      if (!network || network.host !== connected?.host) {
        close(true)
        offline()
        return
      }
      const previous = connected.peers
      connected = network
      if ([...previous].some((ip) => !network.peers.has(ip))) listener?.closeAllConnections()
      monitor(current)
    }, 30000)
    refresh.unref()
  }
  function unavailable() {
    return new Error(strings().devices.mobile.tailscaleUnavailable)
  }
  async function start(current: number) {
    const network = await tailscaleNetwork()
    if (current !== generation) throw unavailable()
    if (!network) throw unavailable()
    const { host } = network
    const server = createMobileServer({
      host,
      port,
      ...identity().issue(host),
      peers: () => (current === generation && connected ? connected.peers : new Set<string>()),
      action: (token, action, response) => connections.action(token, action, response, host),
      authenticated: (token, removal, versions, response) =>
        connections.authenticated(token, removal, versions, response, host),
    })
    listener = server
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject)
      server.once('close', () => reject(unavailable()))
      server.listen(port, host, () => {
        if (current !== generation) {
          server.close()
          reject(unavailable())
        } else resolve()
      })
    })
    if (current !== generation) throw unavailable()
    connected = network
    monitor(current)
    return host
  }
  function open() {
    if (connected && listener?.listening) return Promise.resolve(connected.host)
    if (opening) return opening
    const current = generation
    opening = start(current).catch(() => {
      if (current === generation) close()
      throw unavailable()
    })
    return opening
  }
  return { open, close, host: () => connected?.host }
}
