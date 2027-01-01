import { afterEach, expect, it, vi } from 'vitest'
import { ugosThirdToken } from './ugosSdk'

afterEach(() => {
  vi.resetModules()
})

/** 装一个假的宿主或浏览器环境。 */
function setupWindow({ isClient, cloudWindow }: { isClient?: boolean; cloudWindow?: unknown }) {
  const win = {
    ...(isClient === undefined ? {} : { isClient }),
    ...(cloudWindow ? { CloudWindow_: cloudWindow } : {}),
    addEventListener() {},
    removeEventListener() {},
    setTimeout,
    clearTimeout,
    location: { href: 'http://192.168.2.2:12345/', reload() {} },
    navigator: { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)' },
    innerWidth: 390,
  }
  vi.stubGlobal('window', win)
  vi.stubGlobal('self', win)
  Object.defineProperty(globalThis, 'navigator', { value: win.navigator, configurable: true, writable: true })
  return win
}

it('takes the third token from the host in the native window', async () => {
  const calls: { cap: string; timeout?: number }[] = []
  setupWindow({
    isClient: true,
    cloudWindow: {
      useCapacity: async (cap: string, _data: unknown, timeout?: number) => {
        calls.push({ cap, timeout })
        return cap === 'getThirdToken' ? { third_token: 'TOKEN_FROM_HOST_123' } : null
      },
    },
  })

  await expect(ugosThirdToken()).resolves.toBe('TOKEN_FROM_HOST_123')
  expect(calls.some((call) => call.cap === 'getThirdToken')).toBe(true)
  expect(calls.every((call) => typeof call.timeout === 'number' && call.timeout > 0)).toBe(true)
})

it('takes no token in a browser without a host', async () => {
  setupWindow({ isClient: false })
  await expect(ugosThirdToken()).resolves.toBeUndefined()
})

it('takes no token without the host marker', async () => {
  setupWindow({})
  await expect(ugosThirdToken()).resolves.toBeUndefined()
})
