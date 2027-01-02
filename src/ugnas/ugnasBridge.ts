import { z } from 'zod'
import type { HarnessEvent, AppBridge } from '../../shared/bridge'
import { REMOTE_API } from '../../shared/ugnasProtocol'
import { encodeArguments, reasonOf, type ConnectionStore } from './ugnasWire'
import { ugosThirdToken } from './ugosSdk'

const UgnasSessionSchema = z.object({ required: z.boolean(), authenticated: z.boolean() })
const UgnasInfoSchema = z.object({
  webEnabled: z.boolean(),
  webPort: z.number().nullable(),
  gatewayHttpPort: z.number().nullable(),
  addresses: z.array(z.string()),
  dataDir: z.string(),
  sharedDir: z.string(),
  sharedEntries: z.array(
    z.object({
      name: z.string(),
      path: z.string(),
      relative: z.string(),
    }),
  ),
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
 * 宿主鉴权头：原生窗口带 `Ugreen-Ttk` 令牌，网关据此确认系统登录态。
 * 浏览器直连没有令牌，返回空对象（那条路径用访问口令 + Cookie）。
 */
async function ugosAuthHeaders(): Promise<Record<string, string>> {
  const token = await ugosThirdToken()
  return token ? { 'Ugreen-Ttk': token } : {}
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

/** 切换工作空间目录（选已授权目录，或手动填写应用内可见的绝对路径）；改动在应用重启后生效。 */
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

/** 已授权目录里可安装的技能（带 SKILL.md 的文件夹）。 */
const UgnasSkillsSchema = z.object({ skills: z.array(z.object({ name: z.string(), path: z.string() })) })

export async function ugnasSkills(): Promise<{ name: string; path: string }[]> {
  const response = await fetch('/api/ugnas/skills', { credentials: 'same-origin' })
  if (!response.ok) throw new Error(`UGOS skills failed: ${response.status}`)
  return UgnasSkillsSchema.parse(await response.json()).skills
}

/**
 * 把用户选好的技能路径交给后端。
 *
 * NAS 上没有系统的文件选择框，所以后端的 showOpenDialog 会读走这里写下的路径，
 * 效果等价于用户在对话框里选了一次。
 */
export async function ugnasPickPath(target: string): Promise<void> {
  const response = await fetch('/api/ugnas/pick', {
    method: 'POST',
    credentials: 'same-origin',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ path: target }),
  })
  if (!response.ok) throw new Error(await reasonOf(response))
}

/**
 * UGOS 原生应用的 AppBridge：所有方法都通过同源 `/api/call/<method>` 调用 NAS 上的后端，
 * 事件通过 `/api/events` (SSE) 推送。用 Proxy 动态映射，上游新增 bridge 方法时无需同步修改此文件。
 */
export function createUgnasBridge(): { bridge: AppBridge; connection: ConnectionStore; isPhone: boolean } {
  const listeners = new Set<(event: HarnessEvent) => void>()
  const watchers = new Set<() => void>()
  let connection: 'online' | 'offline' = 'online'

  const setConnection = (next: 'online' | 'offline') => {
    if (next === connection) return
    connection = next
    for (const watcher of watchers) watcher()
  }

  async function call<T>(method: string, args: unknown[]): Promise<T> {
    const response = await fetch(REMOTE_API.call + method, {
      method: 'POST',
      headers: { 'content-type': 'application/json', ...(await ugosAuthHeaders()) },
      body: JSON.stringify(args, encodeArguments),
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
    // 用 fetch 流读取 SSE：EventSource 不能自定义请求头，而 inner 窗口的事件流需要带 Ugreen-Ttk 令牌
    void (async () => {
      try {
        const response = await fetch(REMOTE_API.events, { headers: await ugosAuthHeaders() })
        if (!response.ok || !response.body) throw new Error(`events failed: ${response.status}`)
        setConnection('online')
        const reader = response.body.getReader()
        const decoder = new TextDecoder()
        let buffer = ''
        for (;;) {
          const { done, value } = await reader.read()
          if (done) break
          buffer += decoder.decode(value, { stream: true })
          let index = buffer.indexOf('\n\n')
          while (index !== -1) {
            const chunk = buffer.slice(0, index)
            buffer = buffer.slice(index + 2)
            for (const line of chunk.split('\n')) {
              if (!line.startsWith('data: ')) continue
              try {
                const event: HarnessEvent = JSON.parse(line.slice(6))
                for (const listener of listeners) listener(event)
              } catch {
                // 心跳等非 JSON 行忽略
              }
            }
            index = buffer.indexOf('\n\n')
          }
        }
      } catch {
        setConnection('offline')
      }
      window.setTimeout(connect, RETRY_MS)
    })()
  }
  connect()

  const base = {
    isMac: false,
    // AppBridge 的数据属性：UGOS 不提供上游 1.0.5 的 WebSocket 手机配对通道。
    // 必须显式置空，否则 Proxy 会把它当成 bridge 方法返回一个函数，App 会据此渲染
    // DeviceEntry，而它没有 subscribe，React 会在渲染期抛错并清空整个页面（白屏）。
    mobileAccess: undefined,
    // 桌面版的数据目录/自动备份依赖 Electron 的文件对话框，UGOS 上由应用中心管理。
    // 显式给出降级实现，避免 Proxy 把它们当 REST 方法调用后返回
    // "xxx is not available on UGOS"，在设置页里显示成红色报错。
    getDataDir: () => ugnasInfo().then((info) => info.dataDir),
    getBackup: () => Promise.resolve(null),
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
function isPhoneLayout(): boolean {
  if (typeof window === 'undefined') return false
  if (/Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent)) return true
  return window.innerWidth < 768
}
