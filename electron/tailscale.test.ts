// @vitest-environment node
import os from 'node:os'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { isTailscaleAddress, tailscaleNetwork } from './tailscale'

const run = vi.hoisted(() => vi.fn())
vi.mock('node:child_process', async () => {
  const { promisify } = await import('node:util')
  return { execFile: Object.assign(vi.fn(), { [promisify.custom]: run }) }
})

const client = '/Applications/Tailscale.app/Contents/MacOS/Tailscale'
const host = '100.80.90.1'
const phone = '100.80.90.2'
const registered = { InNetworkMap: true, TailscaleIPs: [phone, 'fd7a:115c:a1e0::1'] }
const status = {
  BackendState: 'Running',
  Self: { ...registered, Online: true, TailscaleIPs: [host] },
  Peer: { one: registered },
}
const tunnel: os.NetworkInterfaceInfoIPv4 = {
  address: host,
  netmask: '255.255.255.255',
  cidr: host + '/32',
  family: 'IPv4',
  mac: '00:00:00:00:00:00',
  internal: false,
}

beforeEach(() => {
  vi.spyOn(os, 'platform').mockReturnValue('darwin')
  vi.spyOn(os, 'networkInterfaces').mockReturnValue({ utun7: [tunnel] })
  run.mockReset().mockResolvedValue({ stdout: JSON.stringify(status) })
})

afterEach(() => vi.restoreAllMocks())

it('accepts only canonical device IPv4 addresses in the Tailscale range', () => {
  for (const value of ['100.64.0.0', host, '100.127.255.255']) expect(isTailscaleAddress(value)).toBe(true)
  for (const value of [
    '100.63.255.255',
    '100.128.0.0',
    '100.100.0.9',
    '100.100.100.100',
    '100.115.92.1',
    '100.115.93.255',
    '100.080.90.1',
    '100.80.90.256',
    '100.80.90.1\n',
    '::ffff:100.80.90.1',
    '10.10.1.1',
    'localhost',
  ])
    expect(isTailscaleAddress(value)).toBe(false)
})

it('runs only the signed macOS app as a CLI with a bounded direct child process', async () => {
  expect(await tailscaleNetwork()).toEqual({ host, peers: new Set([phone]) })
  expect(run).toHaveBeenNthCalledWith(
    1,
    '/usr/bin/codesign',
    ['--verify', '--strict', expect.stringContaining('W5364U7YZB'), client],
    expect.objectContaining({ timeout: expect.any(Number) }),
  )
  expect(run).toHaveBeenNthCalledWith(
    2,
    client,
    ['status', '--json'],
    expect.objectContaining({ timeout: expect.any(Number), killSignal: 'SIGKILL', env: { TAILSCALE_BE_CLI: '1' } }),
  )
})

it('does not start any process without a possible Tailscale interface', async () => {
  vi.mocked(os.networkInterfaces).mockReturnValue({ en0: [{ ...tunnel, address: '192.168.3.20' }] })
  expect(await tailscaleNetwork()).toBeUndefined()
  expect(run).not.toHaveBeenCalled()
})

it('does not invoke an unavailable or unverified Tailscale client', async () => {
  run.mockRejectedValueOnce(new Error('invalid signature'))
  expect(await tailscaleNetwork()).toBeUndefined()
  expect(run).toHaveBeenCalledTimes(1)
})

it('discards partial or invalid CLI output rather than exposing command details', async () => {
  run.mockResolvedValueOnce({}).mockRejectedValueOnce(new Error('timeout'))
  expect(await tailscaleNetwork()).toBeUndefined()
  run.mockResolvedValueOnce({}).mockResolvedValueOnce({ stdout: '{' })
  expect(await tailscaleNetwork()).toBeUndefined()
})

it('refuses stale status when Tailscale has stopped or the tunnel address disappeared', async () => {
  for (const value of [
    { ...status, BackendState: 'Stopped' },
    { ...status, Self: { ...status.Self, Online: false } },
    { ...status, Self: { ...status.Self, TailscaleIPs: [phone] } },
  ]) {
    run.mockResolvedValueOnce({}).mockResolvedValueOnce({ stdout: JSON.stringify(value) })
    expect(await tailscaleNetwork()).toBeUndefined()
  }
  vi.mocked(os.networkInterfaces)
    .mockReturnValueOnce({ utun7: [tunnel] })
    .mockReturnValue({})
  expect(await tailscaleNetwork()).toBeUndefined()
})

it('only permits named peer addresses from the network map, never advertised routes or stale peers', async () => {
  const Peer = {
    one: { ...registered, AllowedIPs: ['100.64.0.0/10'] },
    two: { ...registered, InNetworkMap: false, TailscaleIPs: ['100.80.90.3'] },
    three: { ...registered, Expired: true, TailscaleIPs: ['100.80.90.4'] },
    four: { ...registered, TailscaleIPs: [host, '192.168.3.20', '100.100.100.100'] },
  }
  run.mockResolvedValueOnce({}).mockResolvedValueOnce({ stdout: JSON.stringify({ ...status, Peer }) })
  expect(await tailscaleNetwork()).toEqual({ host, peers: new Set([phone]) })
})
