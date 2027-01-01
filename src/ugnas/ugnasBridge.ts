import { z } from 'zod'
import type { HarnessEvent, AppBridge } from '../../shared/bridge'
import { REMOTE_API } from '../../shared/devices'
import { encodeBytes, reasonOf, type ConnectionStore } from '../remote/remoteBridge'

const UgnasSessionSchema = z.object({ required: z.boolean(), authenticated: z.boolean() })
const UgnasInfoSchema = z.object({
  webEnabled: z.boolean(),
  webPort: z.number().nullable(),
  gatewayHttpPort: z.number().nullable(),
  addresses: z.array(z.string()),
  sharedDir: z.string(),
  sharedEntries: z.array(z.string()),
  workspaceRoot: z.string(),
  defaultWorkspaceRoot: z.string(),
})
const ErrorBody = z.object({ message: z.string().optional() })

const RETRY_MS = 3_000
const AUTH_API = '/api/auth'
const pathOf = (filePath: string) => filePath.split('/').map(encodeURIComponent).join('/')

interface UgnasSession {
  required: boolean
  authenticated: boolean
}

export type UgnasInfo = z.infer<typeof UgnasInfoSchema>

/**
 * 是否运行在 UGOS 桌面原生窗口（open_type: inner）。
 * inner 窗口由系统加载，带 UGOS 注入的宿主标记；浏览器直连（web 端口）没有这些标记。
 */
export function inUgosWindow(): boolean {
  if (typeof window === 'undefined') return false
  // UGOS 桌面窗口注入的宿主标识（Electron webview 环境，user agent 带 UGOS/Desktop 标记）
  const host = Reflect.get(window, '__ugos_host__')
  return /UGOS|Ugreen/i.test(navigator.userAgent) || host === true
}

/** 应用运行环境：inner 原生窗口（网关鉴权免口令）或浏览器直连（需口令）。 */ export async function ugnasEnvironment(): Promise<
  'ugos-window' | 'browser'
> {
  return inUgosWindow() ? 'ugos-window' : 'browser'
}

/** 查询是否需要访问口令以及当前浏览器是否已建立会话（Cookie 由浏览器自动携带）。 */
export async function ugnasSession(): Promise<UgnasSession> {
  const response = await fetch(`${AUTH_API}/session`, { credentials: 'same-origin' })
  if (!response.ok) throw new Error(`UGOS session check failed: ${response.status}`)
  return UgnasSessionSchema.parse(await response.json())
}

/** Web 浏览器访问设置页数据：IP、端口、开关状态与授权的工作空间目录。 */
export async function ugnasInfo(): Promise<UgnasInfo> {
  const response = await fetch('/api/ugnas/info', { credentials: 'same-origin' })
  if (!response.ok) throw new Error(`UGOS info failed: ${response.status}`)
  return UgnasInfoSchema.parse(await response.json())
}

const UgnasWorkspaceResult = z.object({ restartRequired: z.boolean(), root: z.string() })
const UgnasWebResult = z.object({ ok: z.boolean(), webEnabled: z.boolean(), webPort: z.number().nullable() })

/** 切换工作空间目录（只能选已授权挂载的目录）；改动在应用重启后生效。 */
export async function ugnasSetWorkspace(root: string): Promise<z.infer<typeof UgnasWorkspaceResult>> {
  const response = await fetch('/api/ugnas/workspace', {
    method: 'POST',
    credentials: 'same-origin',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ root }),
  })
  if (!response.ok) throw new Error(await reasonOf(response))
  return UgnasWorkspaceResult.parse(await response.json())
}

/** 开启/关闭 Web 浏览器访问，并指定端口（0 表示用系统分配的端口）；立即生效。 */
export async function ugnasSetWeb(enabled: boolean, port?: number): Promise<z.infer<typeof UgnasWebResult>> {
  const response = await fetch('/api/ugnas/web', {
    method: 'POST',
    credentials: 'same-origin',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ enabled, ...(port === undefined ? {} : { port }) }),
  })
  if (!response.ok) throw new Error(await reasonOf(response))
  return UgnasWebResult.parse(await response.json())
}

/** 提交访问口令，成功后服务端设置 HttpOnly 会话 Cookie。 */
export async function ugnasLogin(password: string): Promise<void> {
  const response = await fetch(`${AUTH_API}/login`, {
    method: 'POST',
    credentials: 'same-origin',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ password }),
  })
  if (!response.ok) {
    const reason = ErrorBody.safeParse(await response.json().catch(() => null))
    throw new Error(
      reason.success
        ? (reason.data.message ?? `UGOS login failed: ${response.status}`)
        : `UGOS login failed: ${response.status}`,
    )
  }
}

/**
 * UGOS 原生应用的 AppBridge：所有方法都通过同源 `/api/call/<method>` 调用 NAS 上的后端，
 * 事件通过 `/api/events` (SSE) 推送。用 Proxy 动态映射，上游新增 bridge 方法时无需同步修改此文件。
 */
export function createUgnasBridge(): { bridge: AppBridge; connection: ConnectionStore; isPhone: boolean } {
  const listeners = new Set<(event: HarnessEvent) => void>()
  const watchers = new Set<() => void>()
  let connection: 'online' | 'offline' = 'online'
  let source: EventSource | null = null

  const setConnection = (next: 'online' | 'offline') => {
    if (next === connection) return
    connection = next
    for (const watcher of watchers) watcher()
  }

  async function call<T>(method: string, args: unknown[]): Promise<T> {
    const response = await fetch(REMOTE_API.call + method, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(args, encodeBytes),
    }).catch(() => null)
    if (!response) {
      setConnection('offline')
      throw new Error('UGOS backend unreachable')
    }
    setConnection('online')
    if (!response.ok) throw new Error(await reasonOf(response))
    return response.json()
  }

  function connect() {
    source?.close()
    const next = new EventSource(REMOTE_API.events)
    source = next
    next.onopen = () => setConnection('online')
    next.onmessage = (message) => {
      const event: HarnessEvent = JSON.parse(message.data)
      for (const listener of listeners) listener(event)
    }
    next.onerror = () => {
      setConnection('offline')
      if (next.readyState === EventSource.CLOSED) window.setTimeout(connect, RETRY_MS)
    }
  }
  connect()

  const base = {
    isMac: false,
    attachmentUrl: (filePath: string) => REMOTE_API.attachment + pathOf(filePath),
    miniAppUrl: (botId: string, miniAppId: string, version: number, dataAt: number | null) =>
      `${REMOTE_API.miniApp}${encodeURIComponent(botId)}/${encodeURIComponent(miniAppId)}/${version}?data=${dataAt ?? 0}`,
    onEvent(listener: (event: HarnessEvent) => void) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
  }

  const proxied = new Proxy(base, {
    get(target, prop) {
      if (prop in target) return Reflect.get(target, prop)
      if (typeof prop !== 'string') return undefined
      return (...args: unknown[]) => call(prop, args)
    },
  })
  // biome-ignore lint/nursery/noUnsafeTypeAssertion: Proxy 动态映射上游 AppBridge 的全部方法
  const bridge = proxied as unknown as AppBridge

  return {
    bridge,
    connection: {
      get: () => connection,
      subscribe(onChange) {
        watchers.add(onChange)
        return () => watchers.delete(onChange)
      },
    },
    isPhone: isPhoneLayout(),
  }
}

/**
 * 是否手机端布局：优先看 UA（手机浏览器/UGOS 手机客户端），窄屏窗口也算。
 * 实时计算，窗口缩放或横竖屏切换后立即生效。
 */
export function isPhoneLayout(): boolean {
  if (typeof window === 'undefined') return false
  if (/Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent)) return true
  return window.innerWidth < 768
}
