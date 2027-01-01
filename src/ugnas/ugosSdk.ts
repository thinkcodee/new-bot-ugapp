/**
 * UGOS Core（JS-SDK）接入。
 *
 * `open_type: inner` 的应用在 UGOS 桌面内以独立窗口打开，宿主会注入 `window.CloudWindow_`
 * 与 `window.isClient`。前端用 `getThirdToken` 能力拿到第三方令牌，并在每个 API 请求里带上
 * `Ugreen-Ttk` 头；系统网关校验通过后，才会向后端注入 `Ugreen-User-ID` 等用户信息。
 *
 * 浏览器直连（web 端口）没有宿主环境，拿不到令牌，也不该尝试。
 */

import { z } from 'zod'

/** 宿主能力调用的最小接口：useCapacity('getThirdToken') 返回第三方令牌。 */
type HostCapacity = { useCapacity: (cap: string, data?: unknown, timeout?: number) => Promise<unknown> }

const HostWindowSchema = z.custom<HostCapacity>(
  (value) => typeof value === 'object' && value !== null && typeof Reflect.get(value, 'useCapacity') === 'function',
)

const ThirdTokenSchema = z.object({ third_token: z.string().optional() })

/** 取第三方令牌的超时（毫秒）：宿主无响应时快速失败，不拖慢页面加载。 */
const TOKEN_TIMEOUT_MS = 3_000

/** 从 window 上取宿主单例（window.CloudWindow_ 就是 CloudWindow 实例），避免类型断言。 */
function hostWindow(): HostCapacity | undefined {
  if (typeof window === 'undefined') return undefined
  const parsed = HostWindowSchema.safeParse(Reflect.get(window, 'CloudWindow_'))
  return parsed.success ? parsed.data : undefined
}

/**
 * 是否运行在 UGOS 桌面原生窗口。
 *
 * 判断依据是宿主注入的 `window.isClient`（SDK 内部也用 `window.isClient || top.window.isClient`
 * 判断自己是否在宿主里）。**不能用 `window.CloudWindow_` 判断**：SDK 在没有宿主时也会自己
 * 创建一个实例（`window.CloudWindow_ ||= new CloudWindow()`），浏览器直连时它同样存在。
 */
export function inUgosWindow(): boolean {
  if (typeof window === 'undefined') return false
  const client = Reflect.get(window, 'isClient')
  if (client === true) return true
  // 部分宿主版本只在 top 上标记
  try {
    if (window.top && window.top !== window) return Reflect.get(window.top, 'isClient') === true
  } catch {
    // 跨域访问 top 会抛错，忽略
  }
  return false
}

let initPromise: Promise<void> | undefined

/** 初始化 SDK（只做一次）；不在宿主环境时静默跳过。 */
async function ensureSdk(): Promise<void> {
  if (!inUgosWindow()) return
  initPromise ??= (async () => {
    try {
      const core = await import('@ugreen-nas/core')
      await core.default.init()
    } catch {
      // 初始化失败时后续的令牌获取会再报错，这里不阻断页面加载
    }
  })()
  await initPromise
}

let tokenPromise: Promise<string | undefined> | undefined

/**
 * 取第三方令牌（`Ugreen-Ttk`）。
 * 浏览器直连没有宿主能力，返回 undefined——那条路径走访问口令。
 */
export async function ugosThirdToken(): Promise<string | undefined> {
  if (!inUgosWindow()) return undefined
  if (!tokenPromise) {
    tokenPromise = (async () => {
      await ensureSdk()
      const host = hostWindow()
      if (!host) return undefined
      try {
        const info = await host?.useCapacity('getThirdToken', undefined, TOKEN_TIMEOUT_MS)
        const parsed = ThirdTokenSchema.safeParse(info)
        const token = parsed.success ? parsed.data.third_token : undefined
        return token && token.length > 0 ? token : undefined
      } catch {
        return undefined
      }
    })()
  }
  return tokenPromise
}
