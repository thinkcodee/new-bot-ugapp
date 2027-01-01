import { execFile } from 'node:child_process'
import { isIPv4 } from 'node:net'
import os from 'node:os'
import { promisify } from 'node:util'
import { z } from 'zod'

const run = promisify(execFile)
const CLIENT = '/Applications/Tailscale.app/Contents/MacOS/Tailscale'
const REQUIREMENT = [
  'anchor apple generic',
  '(identifier "io.tailscale.ipn.macos" or identifier "io.tailscale.ipn.macsys")',
  '(certificate leaf[subject.OU] = "W5364U7YZB" or entitlement["com.apple.developer.team-identifier"] = "W5364U7YZB")',
].join(' and ')
const NodeStatus = z.object({
  TailscaleIPs: z.array(z.string()),
  InNetworkMap: z.boolean(),
  Expired: z.boolean().optional(),
})
const Status = z.object({
  BackendState: z.literal('Running'),
  Self: NodeStatus.extend({ Online: z.literal(true), InNetworkMap: z.literal(true) }),
  Peer: z.record(z.string(), NodeStatus).nullable(),
})

export async function tailscaleNetwork(): Promise<{ host: string; peers: ReadonlySet<string> } | undefined> {
  if (os.platform() !== 'darwin') return
  try {
    if (!tunnelAddresses().length) return
    await run('/usr/bin/codesign', ['--verify', '--strict', '-R=' + REQUIREMENT, CLIENT], {
      timeout: 5000,
      killSignal: 'SIGKILL',
    })
    // The macOS app can open its GUI without this flag. Launch directly so a timeout also kills the CLI.
    const { stdout } = await run(CLIENT, ['status', '--json'], {
      env: { TAILSCALE_BE_CLI: '1' },
      timeout: 3000,
      maxBuffer: 4 * 1024 * 1024,
      killSignal: 'SIGKILL',
    })
    const { Self, Peer } = Status.parse(JSON.parse(stdout))
    const host = tunnelAddresses().find((address) => Self.TailscaleIPs.includes(address))
    if (!host || Self.Expired) return
    const peers = new Set<string>()
    for (const peer of Object.values(Peer ?? {})) {
      if (!peer.InNetworkMap || peer.Expired) continue
      for (const address of peer.TailscaleIPs) {
        if (address !== host && isTailscaleAddress(address)) peers.add(address)
      }
    }
    return { host, peers }
  } catch {
    // Command failures may contain account and network details. The caller reports only availability.
    return
  }
}

function tunnelAddresses() {
  return Object.entries(os.networkInterfaces())
    .filter(([name]) => /^utun\d+$/.test(name))
    .flatMap(([, entries]) => entries ?? [])
    .filter((entry) => !entry.internal && isTailscaleAddress(entry.address))
    .map((entry) => entry.address)
}

export function isTailscaleAddress(address: string) {
  if (!isIPv4(address)) return false
  const [first, second, third] = address.split('.').map(Number)
  if (first !== 100 || second < 64 || second > 127) return false
  if (second === 100 && (third === 0 || third === 100)) return false
  if (second === 115 && (third === 92 || third === 93)) return false
  return true
}
