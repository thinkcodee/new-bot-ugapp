import { expect, it, vi } from 'vitest'
import type { AppBridge } from '../../shared/bridge'
import { createUgnasBridge } from './ugnasBridge'

/**
 * AppBridge 里的「数据属性」（相对方法而言）。用类型计算而不是手写清单：上游若新增
 * 一个可选对象字段，下面的 satisfies 会在编译期报缺键，提醒 UGOS 侧补上对应处理。
 */
type DataKey = {
  [K in keyof AppBridge]-?: NonNullable<AppBridge[K]> extends (...args: never[]) => unknown ? never : K
}[keyof AppBridge]

const DATA_PROPERTIES = { isMac: null, mobileAccess: null } satisfies Record<DataKey, null>

function bridgeWithoutNetwork(): AppBridge {
  vi.useFakeTimers()
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => ({ ok: false, status: 0 })),
  )
  try {
    return createUgnasBridge().bridge
  } finally {
    vi.useRealTimers()
    vi.unstubAllGlobals()
  }
}

it('does not expose AppBridge data properties as callable methods', () => {
  const bridge = bridgeWithoutNetwork()
  for (const property of Object.keys(DATA_PROPERTIES)) {
    expect(typeof Reflect.get(bridge, property), property).not.toBe('function')
  }
})

it('leaves the upstream mobile pairing bridge absent, as UGOS has its own phone UI', () => {
  expect(Reflect.get(bridgeWithoutNetwork(), 'mobileAccess')).toBeUndefined()
})

it('still maps a real bridge method to a REST call', () => {
  expect(typeof Reflect.get(bridgeWithoutNetwork(), 'getLanguage')).toBe('function')
})

it('degrades the Electron-only data and backup calls without a REST 404', async () => {
  const fetchMock = vi.fn(async (_url: string) => ({ ok: false, status: 0 }))
  vi.useFakeTimers()
  vi.stubGlobal('fetch', fetchMock)
  try {
    const bridge = createUgnasBridge().bridge
    expect(await bridge.getBackup()).toBeNull()
    // getDataDir 读的是 /api/ugnas/info，不能落到 /api/call/getDataDir（那里会 404）
    await bridge.getDataDir().catch(() => {})
    const urls = fetchMock.mock.calls.map(([url]) => String(url))
    expect(urls).toContain('/api/ugnas/info')
    expect(urls.some((url) => url.includes('/api/call/getDataDir'))).toBe(false)
  } finally {
    vi.useRealTimers()
    vi.unstubAllGlobals()
  }
})
