/**
 * NewBot UGOS 原生后端入口。
 *
 * 复用 NewBot 的 handlers / harness / store，通过 UGOS 动态端口提供与桌面远程访问一致的
 * `/api/call/*` + `/api/events` 协议，同时伺服 UGOS 安装目录下的 `www` 前端静态资源。
 * 与 Electron 主进程的差异：没有 BrowserWindow、系统托盘与自动更新，由 UGOS 管理端口和生命周期。
 */
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto'
import fs from 'node:fs'
import http, { type IncomingMessage, type ServerResponse } from 'node:http'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { z } from 'zod'
import { createHandlers, type Handler } from '../../electron/handlers'
import { DATABASE_FILE, LIBRARY_DIR } from '../../electron/dataDir'
import { savedLanguage } from '../../electron/language'
import { imageResponse, miniAppResponse, pdfResponse } from '../../electron/libraryResponses'
import { scheduleRoutines } from '../../harness/routines'
import { createStore } from '../../harness/store'
import { isPdf } from '../../shared/attachment'
import { app as electronApp } from 'electron'
import type { HarnessEvent } from '../../shared/bridge'
import { SKILL_FILE } from '../../shared/skill'
import { BYTES_KEY, REMOTE_API, UNDEFINED_KEY } from '../../shared/ugnasProtocol'
import { setLanguage } from '../../shared/language'
import { strings } from '../../shared/strings'
import { DATA_HOME, pendingPickFile } from './electron-shim'
import { libraryFileResponse } from './libraryResponse'
import { readSettings, writeSettings, type UgnasSettings } from './workspaceConfig'

const FOLLOW_UP_TICK_MS = 30_000
const PING_MS = 15_000
const MAX_BODY_BYTES = 64 * 1024 * 1024 // 附件上限（含 base64 编码余量）
const SESSION_COOKIE = 'ugnas_session'
const SESSION_TTL_MS = 7 * 24 * 60 * 60 * 1000
const LOGIN_WINDOW_MS = 10 * 60 * 1000
const LOGIN_MAX_ATTEMPTS = 10
// UGOS tab 模式无法使用桌面 JS-SDK 鉴权，访问口令由用户在应用设置页配置（parameters 注入同名环境变量）。
const ACCESS_TOKEN = (process.env.UGNAS_ACCESS_TOKEN || '').trim()

// 仅把与网页端相关的事件推送给浏览器，桌面窗口/菜单/更新事件不外发
const DEVICE_EVENTS: ReadonlySet<HarnessEvent['kind']> = new Set([
  'entry',
  'routine-reviews',
  'deleted',
  'streaming',
  'busy',
  'queued',
  'activity',
  'bot-created',
  'bot-renamed',
  'routines',
  'flows',
  'duty',
  'okr-mode',
  'skills',
  'mini-apps',
  'mini-app-data',
  'library',
  'tasks',
  'task-process',
  'decisions',
  'unignored',
  'models',
  'error',
])

const BIN_DIR = path.dirname(fileURLToPath(import.meta.url)) // 运行时位于 <安装目录>/bin
const HOME = process.env.UGAPP_DATA_DIR || path.resolve(BIN_DIR, '..', 'data')
const DATA_DIR = path.join(HOME, 'data')
const INSTALL_DIR = process.env.UGAPP_INSTALL_DIR || path.resolve(BIN_DIR, '..')
const WWW_DIR = process.env.UGNAS_WWW_DIR || path.join(INSTALL_DIR, 'www')
const HOST = '127.0.0.1' // project.yaml dynamic_port.http.scope = loopback，由 UGOS 网关代理访问
// inner 窗口由 UGOS 网关代理并注入用户信息（Ugreen-Ttk 鉴权），无需口令；
// 浏览器直连（手机/局域网）走独立的 web 服务，需要访问口令。

function dynamicHttpPort(): number {
  const direct = process.env.APP_HTTP_PORT || process.env.UGAPP_PORT_HTTP
  if (direct && /^\d+$/.test(direct)) return Number(direct)
  try {
    const ports: unknown = JSON.parse(process.env.UGAPP_PORTS_JSON || '{}')
    if (ports && typeof ports === 'object' && 'http' in ports && typeof ports.http === 'number' && ports.http > 0)
      return ports.http
  } catch {
    // 非法环境变量时回退到默认端口
  }
  return 21010
}

/** Node 系统错误码（如 EADDRINUSE），用于给用户可读的提示。 */
function errorCode(error: unknown): string | undefined {
  if (error && typeof error === 'object' && 'code' in error) {
    const code: unknown = error.code
    if (typeof code === 'string') return code
  }
  return undefined
}

/** 系统为浏览器直连分配的动态端口（project.yaml 的 web 端口组，scope: all）。 */
function systemWebPort(): number | undefined {
  const direct = process.env.APP_WEB_PORT || process.env.UGAPP_PORT_WEB
  if (direct && /^\d+$/.test(direct)) return Number(direct)
  try {
    const ports: unknown = JSON.parse(process.env.UGAPP_PORTS_JSON || '{}')
    if (ports && typeof ports === 'object' && 'web' in ports && typeof ports.web === 'number' && ports.web > 0)
      return ports.web
  } catch {
    // 解析失败则没有可用端口
  }
  return undefined
}

const LISTEN_PORT = dynamicHttpPort()

class HttpError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message)
  }
}

const EncodedBytes = z.object({ [BYTES_KEY]: z.string() })
const EncodedUndefined = z.object({ [UNDEFINED_KEY]: z.literal(true) })
const reviveBytes = (_key: string, value: unknown) => {
  const encoded = EncodedBytes.safeParse(value)
  return encoded.success ? Buffer.from(encoded.data[BYTES_KEY], 'base64') : value
}

/** A bridge call's arguments, with the optional ones put back as `undefined` like Electron IPC would. */
function reviveArgument(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(reviveArgument)
  return EncodedUndefined.safeParse(value).success ? undefined : value
}

function reviveArguments(parsed: unknown[]): unknown[] {
  return parsed.map(reviveArgument)
}

async function bodyOf(request: IncomingMessage, maxBytes: number): Promise<string> {
  const chunks: Buffer[] = []
  let size = 0
  for await (const chunk of request) {
    const bytes = Buffer.from(chunk)
    size += bytes.byteLength
    if (size > maxBytes) throw new HttpError(413, 'Request body too large')
    chunks.push(bytes)
  }
  return Buffer.concat(chunks).toString('utf8')
}

function sendJson(response: ServerResponse, value: unknown) {
  response.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' })
  response.end(JSON.stringify(value))
}

const MIME: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
}

function sendStatic(response: ServerResponse, urlPath: string) {
  const decoded = decodeURIComponent(urlPath)
  const relative = decoded === '/' || decoded === '' ? 'index.html' : decoded.replace(/^\/+/, '')
  const full = path.resolve(WWW_DIR, relative)
  if (full !== WWW_DIR && !full.startsWith(WWW_DIR + path.sep)) {
    response.writeHead(403).end('Forbidden')
    return
  }
  let file = full
  try {
    if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html')
  } catch {
    // SPA 路由回退到首页
    file = path.join(WWW_DIR, 'index.html')
  }
  try {
    const bytes = fs.readFileSync(file)
    response.writeHead(200, {
      'content-type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
      'x-content-type-options': 'nosniff',
    })
    response.end(bytes)
  } catch {
    response.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' }).end('Not found')
  }
}

async function sendResponse(response: ServerResponse, web: Response) {
  const headers = [...web.headers].filter(
    ([name]) => !['content-encoding', 'content-length', 'transfer-encoding', 'connection'].includes(name),
  )
  response.writeHead(web.status, {
    ...Object.fromEntries(headers),
    'x-content-type-options': 'nosniff',
  })
  response.end(Buffer.from(await web.arrayBuffer()))
}

function fail(response: ServerResponse, error: unknown) {
  if (response.headersSent) return void response.end()
  const status = error instanceof HttpError ? error.status : 400
  const message = error instanceof Error ? error.message : String(error)
  console.error(`[ugnas] HTTP ${status}: ${message}`)
  response.writeHead(status, { 'content-type': 'application/json; charset=utf-8' }).end(JSON.stringify({ message }))
}

/** 对口令与请求头令牌做常量时间比较，避免通过响应时长侧信道泄露内容。 */
function equalSecret(provided: string | undefined, expected: string): boolean {
  if (!provided) return false
  const a = createHash('sha256').update(provided).digest()
  const b = createHash('sha256').update(expected).digest()
  return timingSafeEqual(a, b)
}

function cookieOf(request: IncomingMessage, name: string): string | undefined {
  const header = request.headers.cookie
  if (!header) return undefined
  for (const part of header.split(';')) {
    const [key, ...rest] = part.trim().split('=')
    if (key === name) return decodeURIComponent(rest.join('='))
  }
  return undefined
}

const sessions = new Map<string, number>()
const loginAttempts = new Map<string, { count: number; resetAt: number }>()

function authenticated(request: IncomingMessage): boolean {
  if (!ACCESS_TOKEN) return true
  const token = cookieOf(request, SESSION_COOKIE)
  if (token) {
    const expires = sessions.get(token)
    if (expires && expires > Date.now()) return true
    if (expires) sessions.delete(token)
  }
  // 兼容脚本或反代直接携带 X-Ugnas-Token 的场景
  return equalSecret(request.headers['x-ugnas-token'], ACCESS_TOKEN)
}

/**
 * 请求来自哪个入口。
 *
 * - `gateway`：UGOS 网关转发的应用端口（PC 原生窗口、手机端原生窗口、经网关的浏览器）。
 *   这个端口只在 NAS 本机与局域网可达，且网关本身要求 UGOS 登录态。
 * - `web`：浏览器直连端口，监听 0.0.0.0，任何人都能访问，因此需要访问口令。
 */
type Entry = 'gateway' | 'web'

/**
 * 浏览器直连是否需要访问口令。
 *
 * 网关入口免口令：UGOS 网关已经校验了系统登录态，原生窗口不该再问一次口令。
 * 直连端口面向整个局域网，必须凭口令才能读应用里的数据。
 */
function needsPassword(entry: Entry): boolean {
  return entry === 'web' && Boolean(ACCESS_TOKEN)
}

/** 同源校验：解析 Origin 的主机名与 Host 头比较（忽略协议与端口，兼容网关 Host 重写）。 */
function isSameHost(origin: string, hostHeader: string | undefined): boolean {
  if (!hostHeader) return false
  try {
    const originHost = new URL(origin).hostname
    // Host 头可能形如 host:port，也可能被网关重写为裸主机名
    const requestHost = hostHeader.split(':')[0]
    return originHost === requestHost
  } catch {
    return false
  }
}

/**
 * 用户授权的可访问目录（allow_add_access_path）。
 *
 * 官方文档说授权目录会「软链」到应用安装目录的 shared/ 下，但不同 UGOS 版本的做法
 * 不一致：这台 NAS 上是 bind mount 出来的**真实目录**，层级保留了授权时的原路径
 * （例如授权 /volume2/data/app/NewBot 后，shared/ 下是 volume2/data/app/NewBot）。
 * 所以这里两种都支持：软链读它的目标，真实目录则把它当根，并把下级目录一并列出。
 */
const SHARED_DIR = process.env.UGAPP_SHARED_DIR || path.join(INSTALL_DIR, 'shared')

/** shared/ 下的一个可选项：显示名、绝对路径，以及它相对于 shared/ 的路径。 */
interface SharedEntry {
  /** 显示给用户的名字：软链用软链名，真实目录用最后一层目录名。 */
  name: string
  /** 应用内可见的绝对路径。 */
  path: string
  /** 相对于 shared/ 的相对路径，作为切换工作空间时的标识。 */
  relative: string
}

/**
 * 列出 shared/ 下所有可授权的目录（含下级），最多展开三层，避免无限递归。
 *
 * 授权目录在 UGOS 上是软链（shared/volume2/data/app/NewBot -> /volume2/data/app/NewBot），
 * 链接目标是应用沙箱里的真实路径，与 shared/ 的路径前缀完全不同，所以这里不做前缀
 * 比较，而是把 shared/ 下的每一层都当成一个「可授权项」。
 */
function sharedEntries(): SharedEntry[] {
  const walk = (dir: string, relative: string, depth: number): SharedEntry[] => {
    if (depth > 3) return []
    let names: string[]
    try {
      names = fs.readdirSync(dir).filter((name) => !name.startsWith('.'))
    } catch {
      return []
    }
    const found: SharedEntry[] = []
    for (const name of names.sort()) {
      const full = path.join(dir, name)
      const childRelative = relative ? `${relative}/${name}` : name
      let real = ''
      try {
        real = fs.realpathSync(full)
      } catch {
        continue // 断掉的软链
      }
      let isDirectory = false
      try {
        isDirectory = fs.statSync(full).isDirectory()
      } catch {
        continue
      }
      if (!isDirectory) continue
      const children = walk(full, childRelative, depth + 1)
      // 真实目录下面可能还挂着更深的授权目录（volume2/data/app/NewBot 这种层级）。
      // 只把最深的叶子列出来，中间层是它的路径前缀，列出来没有意义。
      if (children.length > 0) found.push(...children)
      else found.push({ name, path: real, relative: childRelative })
    }
    return found
  }
  return walk(SHARED_DIR, '', 0)
}

/**
 * 判断某个目录是不是已授权的目录（或它的子目录）。
 *
 * 白名单来自 shared/ 下的实际条目：软链条目按链接目标比较，真实目录条目按它自己比较。
 * 这样既能接受 shared/ 下的软链（目标在应用沙箱里是 /volume2/... 这种真实路径），
 * 又不会放开 shared/ 之外的任意路径。
 */
function isAuthorizedFolder(target: string): boolean {
  const entries = sharedEntries()
  if (entries.length === 0) return false
  for (const entry of entries) {
    if (target === entry.path) return true
    if (target.startsWith(entry.path + path.sep)) return true
  }
  return false
}

/** 可安装的技能：已授权目录里带 SKILL.md 的文件夹。 */
function skillFolders(): { name: string; path: string }[] {
  const found: { name: string; path: string }[] = []
  const seen = new Set<string>()
  const walk = (dir: string, depth: number) => {
    if (depth > 4) return
    let names: string[]
    try {
      names = fs.readdirSync(dir).filter((name) => !name.startsWith('.'))
    } catch {
      return
    }
    for (const name of names.sort()) {
      const full = path.join(dir, name)
      let stat: fs.Stats
      try {
        stat = fs.statSync(full)
      } catch {
        continue
      }
      if (!stat.isDirectory()) continue
      if (fs.existsSync(path.join(full, SKILL_FILE))) {
        if (!seen.has(full)) {
          seen.add(full)
          found.push({ name, path: full })
        }
        continue // skill 文件夹里面不再找嵌套的 skill
      }
      walk(full, depth + 1)
    }
  }
  // 从 shared/ 下的实际条目出发：软链的链接目标在应用沙箱里是真实路径，
  // 用条目自己的路径拼出来，目录名才对得上。
  for (const entry of sharedEntries()) {
    const real = fs.existsSync(entry.path) ? entry.path : path.join(SHARED_DIR, entry.relative)
    walk(real, 0)
  }
  return found
}

/** NAS 的局域网地址（IPv4，回环除外）：展示在设置页供浏览器输入。 */
function lanAddresses(): string[] {
  const results: string[] = []
  for (const nics of Object.values(os.networkInterfaces())) {
    for (const nic of nics ?? []) {
      if (nic.family === 'IPv4' && !nic.internal) results.push(nic.address)
    }
  }
  return results
}

/** UGOS 网关分配给本应用的对外 HTTP 端口（nginx server 监听端口）。 */
function gatewayHttpPort(): number | null {
  // 系统为 proxy_path 应用分配 10023/10024 风格的访问端口；端口由系统管理，应用从环境变量读不到时返回 null
  const envPort = process.env.UGAPP_GATEWAY_HTTP_PORT
  if (envPort && /^\d+$/.test(envPort)) return Number(envPort)
  return null
}

/**
 * 工作空间根目录：用户在设置里选定的已授权挂载目录（shared/ 下的软链），
 * 未设置时用应用数据目录下的 library/。
 */
function workspaceRoot(): string | undefined {
  const settings = readSettings(DATA_DIR)
  if (!settings.workspaceRoot) return undefined
  const root = settings.workspaceRoot
  try {
    // 目录必须存在且是目录，否则回退到默认位置
    return fs.statSync(root).isDirectory() ? root : undefined
  } catch {
    return undefined
  }
}

function clientKey(request: IncomingMessage): string {
  return request.socket.remoteAddress || 'unknown'
}

function tooManyLogins(request: IncomingMessage): boolean {
  const key = clientKey(request)
  const now = Date.now()
  const entry = loginAttempts.get(key)
  if (!entry || entry.resetAt <= now) {
    loginAttempts.set(key, { count: 0, resetAt: now + LOGIN_WINDOW_MS })
    return false
  }
  return entry.count >= LOGIN_MAX_ATTEMPTS
}

function recordFailedLogin(request: IncomingMessage) {
  const key = clientKey(request)
  const now = Date.now()
  const entry = loginAttempts.get(key)
  if (!entry || entry.resetAt <= now) {
    loginAttempts.set(key, { count: 1, resetAt: now + LOGIN_WINDOW_MS })
  } else {
    entry.count += 1
  }
}

function setSessionCookie(response: ServerResponse, token: string) {
  // 局域网可能通过 HTTP 访问，因此不设置 Secure；HttpOnly + SameSite=Lax 降低窃取与 CSRF 风险。
  response.setHeader(
    'set-cookie',
    `${SESSION_COOKIE}=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${SESSION_TTL_MS / 1000}`,
  )
}

function clearSessionCookie(response: ServerResponse) {
  response.setHeader('set-cookie', `${SESSION_COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0`)
}

async function main() {
  fs.mkdirSync(DATA_DIR, { recursive: true })
  const store = createStore(path.join(DATA_DIR, DATABASE_FILE))
  const locale = Intl.DateTimeFormat().resolvedOptions().locale
  setLanguage(savedLanguage(HOME, locale))

  const streams = new Set<ServerResponse>()
  let followUpTimer: NodeJS.Timeout | undefined
  let isShuttingDown = false

  // 浏览器直连入口（手机/局域网）：默认关闭，用户在设置页开启时才监听；
  // 端口可自定义（0 表示用系统分配的动态端口），访问需要口令。
  // inner 原生窗口走 UGOS 网关（127.0.0.1:LISTEN_PORT），由网关鉴权注入用户信息。
  let webServer: http.Server | undefined
  let webPortInUse: number | undefined

  const webState = () => ({ enabled: Boolean(webServer), port: webPortInUse })

  const emit = (event: HarnessEvent) => {
    if (!DEVICE_EVENTS.has(event.kind)) return
    const message = `data: ${JSON.stringify(event)}\n\n`
    for (const response of streams) {
      try {
        response.write(message)
      } catch {
        streams.delete(response)
      }
    }
  }

  const core = createHandlers({
    home: HOME,
    dataDir: DATA_DIR,
    // 工作空间根目录：用户可改选已授权挂载的目录（shared/ 下的软链），默认仍是 data/library
    libraryRoot: workspaceRoot(),
    store,
    emit,
    window: () => null,
    onLanguageChange: () => {},
  })
  const handlers: Record<string, Handler> = core.handlers

  // 与 Electron 主进程保持一致的后台例行任务与后续跟进检查
  scheduleRoutines(store, emit, core.harness.startRoutine)
  const checkFollowUps = () => void core.harness.checkFollowUps()
  checkFollowUps()
  followUpTimer = setInterval(checkFollowUps, FOLLOW_UP_TICK_MS)

  const server = http.createServer((request, response) => {
    handle(request, response, 'gateway').catch((error) => fail(response, error))
  })

  async function handle(request: IncomingMessage, response: ServerResponse, entry: Entry) {
    if (isShuttingDown) throw new HttpError(503, 'Shutting down')
    const url = new URL(request.url ?? '/', `http://${request.headers.host || 'localhost'}`)
    const pathname = url.pathname

    // 非 /api 请求直接返回前端静态资源
    if (!pathname.startsWith('/api/')) return sendStatic(response, pathname)

    // 同源校验（防止跨站请求）：只比较主机名，不带协议与端口。
    // UGOS 网关转发时 nginx 会把 Host 重写为 $host（不带端口），浏览器的 Origin 却带协议+端口，
    // 全字符串比较会永远不等，导致登录 POST 被 403 拒绝（实测 'HTTP 403: Same-origin only'）。
    const origin = request.headers.origin
    if (request.method === 'POST' && origin && !isSameHost(origin, request.headers.host))
      throw new HttpError(403, 'Same-origin only')
    // 会话管理：网关入口由系统鉴权，浏览器直连需要访问口令
    if (pathname === '/api/auth/session' && request.method === 'GET')
      return sendJson(response, {
        required: needsPassword(entry),
        authenticated: authenticated(request),
      })

    // 前端「Web 浏览器访问」设置页的数据源：IP、端口、开关与授权的工作空间目录
    if (pathname === '/api/ugnas/info' && request.method === 'GET') {
      return sendJson(response, {
        webEnabled: webState().enabled,
        webPort: webState().port ?? null,
        // UGOS 网关对外端口（10023 http / 10024 https 由系统分配，nginx 代理到本应用）
        gatewayHttpPort: gatewayHttpPort(),
        addresses: lanAddresses(),
        // 数据目录由 UGOS 应用中心分配：只读展示，不在应用内迁移（桌面版的文件对话框不可用）
        dataDir: DATA_DIR,
        sharedDir: SHARED_DIR,
        sharedEntries: sharedEntries(),
        // 当前生效的工作空间：读配置里保存的值（改了还没重启时也能看到新路径），
        // 未设置时用启动时算出的默认位置。
        workspaceRoot: workspaceRoot() ?? core.workspace.root,
        defaultWorkspaceRoot: path.join(DATA_DIR, LIBRARY_DIR),
      })
    }

    // 开启/关闭 Web 浏览器访问，并可指定端口（0 表示由系统自动分配）。
    // 立即生效，无需重启应用。
    if (pathname === '/api/ugnas/web' && request.method === 'POST') {
      const body = z
        .object({ enabled: z.boolean(), port: z.number().int().min(0).max(65535).optional() })
        .parse(JSON.parse(await bodyOf(request, 8192)))
      const next = { ...readSettings(DATA_DIR), webEnabled: body.enabled }
      if (body.port !== undefined) next.webPort = body.port
      writeSettings(DATA_DIR, next)
      const state = await setWebAccess(next)
      if (state.error) throw new HttpError(409, state.error)
      return sendJson(response, { ok: true, webEnabled: state.enabled, webPort: state.port ?? null })
    }

    // 切换工作空间目录：只能选已授权挂载的目录（shared/ 下的软链）或恢复默认
    if (pathname === '/api/ugnas/workspace' && request.method === 'POST') {
      const body = z.object({ root: z.string().trim().max(4096) }).parse(JSON.parse(await bodyOf(request, 8192)))
      const next = body.root
      if (!next) {
        writeSettings(DATA_DIR, {})
        return sendJson(response, { ok: true, restartRequired: true, root: path.join(DATA_DIR, LIBRARY_DIR) })
      }
      // 只允许已授权的目录（shared/ 下的条目）或应用数据目录下的路径，防止越权访问任意路径
      const realData = fs.realpathSync(DATA_DIR)
      let realTarget = ''
      if (next.startsWith('/')) {
        // 手动填写的绝对路径：必须是已授权目录或它的子目录
        try {
          realTarget = fs.realpathSync(next)
        } catch {
          throw new HttpError(400, 'Not a folder')
        }
      } else {
        // 选中的已授权目录：按相对路径解析
        const resolved = path.resolve(SHARED_DIR, next)
        try {
          realTarget = fs.realpathSync(resolved)
        } catch {
          throw new HttpError(400, 'Not an authorized folder')
        }
      }
      const insideData = realTarget === realData || realTarget.startsWith(realData + path.sep)
      if (!insideData && !isAuthorizedFolder(realTarget)) throw new HttpError(400, 'Not an authorized folder')
      if (!fs.statSync(realTarget).isDirectory()) throw new HttpError(400, 'Not a folder')
      writeSettings(DATA_DIR, { workspaceRoot: realTarget })
      return sendJson(response, { ok: true, restartRequired: true, root: realTarget })
    }

    // 可安装的技能：在已授权目录里找带 SKILL.md 的文件夹（NAS 上没有系统文件选择框）
    if (pathname === '/api/ugnas/skills' && request.method === 'GET') {
      return sendJson(response, { skills: skillFolders() })
    }

    // 前端把用户选好的技能路径写下来，shim 的 showOpenDialog 会读走它
    if (pathname === '/api/ugnas/pick' && request.method === 'POST') {
      const body = z.object({ path: z.string().trim().min(1).max(4096) }).parse(JSON.parse(await bodyOf(request, 8192)))
      const target = path.resolve(body.path)
      const realData = fs.realpathSync(DATA_DIR)
      let realTarget = ''
      try {
        realTarget = fs.realpathSync(target)
      } catch {
        throw new HttpError(400, 'Not a folder')
      }
      const insideData = realTarget === realData || realTarget.startsWith(realData + path.sep)
      if (!insideData && !isAuthorizedFolder(realTarget)) throw new HttpError(400, 'Not an authorized folder')
      if (!fs.statSync(realTarget).isDirectory()) throw new HttpError(400, 'Not a folder')
      fs.mkdirSync(DATA_HOME, { recursive: true })
      fs.writeFileSync(pendingPickFile(), realTarget, 'utf8')
      return sendJson(response, { ok: true, path: realTarget })
    }

    if (pathname === '/api/auth/login' && request.method === 'POST') {
      if (!needsPassword(entry)) return sendJson(response, { ok: true, required: false })
      if (tooManyLogins(request)) throw new HttpError(429, 'Too many attempts')
      const body = z.object({ password: z.string() }).parse(JSON.parse(await bodyOf(request, 4096)))
      if (!equalSecret(body.password, ACCESS_TOKEN)) {
        recordFailedLogin(request)
        throw new HttpError(401, 'invalid_password')
      }
      loginAttempts.delete(clientKey(request))
      for (const [key, expires] of sessions) if (expires <= Date.now()) sessions.delete(key)
      const token = randomBytes(32).toString('base64url')
      sessions.set(token, Date.now() + SESSION_TTL_MS)
      setSessionCookie(response, token)
      return sendJson(response, { ok: true })
    }

    if (pathname === '/api/auth/logout' && request.method === 'POST') {
      const token = cookieOf(request, SESSION_COOKIE)
      if (token) sessions.delete(token)
      clearSessionCookie(response)
      return sendJson(response, { ok: true })
    }

    // 浏览器直连需已登录会话；网关入口由 UGOS 系统鉴权，放行
    if (needsPassword(entry) && !authenticated(request)) throw new HttpError(401, 'Unauthorized')

    // UGOS 网关校验后可注入当前登录用户信息，便于后续做多用户隔离与审计
    if (request.headers['ugreen-user-id'])
      process.stdout.write(`[ugnas] request by UGOS user ${request.headers['ugreen-user-id']}\n`)

    if (pathname === REMOTE_API.session) return sendJson(response, { kind: 'paired' }) // UGOS 应用由系统鉴权，无需桌面配对流程

    if (pathname === REMOTE_API.events) {
      response.writeHead(200, {
        'content-type': 'text/event-stream',
        'cache-control': 'no-store',
        connection: 'keep-alive',
      })
      response.write('retry: 3000\n\n')
      streams.add(response)
      const ping = setInterval(() => {
        try {
          response.write('event: ping\ndata: {}\n\n')
        } catch {
          clearInterval(ping)
        }
      }, PING_MS)
      request.on('close', () => {
        clearInterval(ping)
        streams.delete(response)
      })
      return
    }

    if (pathname.startsWith(REMOTE_API.call) && request.method === 'POST') {
      const method = pathname.slice(REMOTE_API.call.length)
      const handler = Object.hasOwn(handlers, method) ? handlers[method] : undefined
      if (!handler) throw new HttpError(404, `${method} is not available on UGOS`)
      const parsed = z.array(z.unknown()).parse(JSON.parse(await bodyOf(request, MAX_BODY_BYTES), reviveBytes))
      const args = reviveArguments(parsed)
      return sendJson(response, (await handler(...args)) ?? null)
    }

    if (pathname.startsWith(REMOTE_API.attachment)) {
      const rel = pathname.slice(REMOTE_API.attachment.length)
      const web = isPdf(rel) ? await pdfResponse(core.workspace, rel) : await imageResponse(core.workspace, rel)
      return sendResponse(response, web)
    }
    if (pathname.startsWith(REMOTE_API.miniApp))
      return sendResponse(response, miniAppResponse(store, core.workspace, pathname.slice(REMOTE_API.miniApp.length)))
    if (pathname.startsWith(REMOTE_API.library))
      return sendResponse(
        response,
        await libraryFileResponse(core.workspace, pathname.slice(REMOTE_API.library.length)),
      )

    throw new HttpError(404, 'Not found')
  }

  function shutdown(signal: string) {
    if (isShuttingDown) return
    isShuttingDown = true
    process.stdout.write(`[ugnas] received ${signal}, shutting down gracefully...\n`)
    clearInterval(followUpTimer)
    for (const response of streams) response.end()
    streams.clear()
    server.close()
    webServer?.close()
    electronApp.emit('will-quit')
    core.harness.stopAllTasks()
    store.close()
    // UGOS 要求收到 SIGTERM 后 10 秒内退出，这里留出余量等待连接释放
    setTimeout(() => process.exit(0), 8_000).unref()
    server.close(() => process.exit(0))
  }

  process.on('SIGTERM', () => shutdown('SIGTERM'))
  process.on('SIGINT', () => shutdown('SIGINT'))

  server.listen(LISTEN_PORT, HOST, () => {
    process.stdout.write(`[ugnas] NewBot listening on http://${HOST}:${LISTEN_PORT}\n`)
    process.stdout.write(`[ugnas] home=${HOME} data=${DATA_DIR} www=${WWW_DIR}\n`)
  })

  // 浏览器直连入口的启停逻辑（定义在 handle 之后但由请求触发时调用，故提升声明即可）
  /** 按配置启停浏览器直连服务；返回失败原因（如端口被占用）。 */
  async function setWebAccess(settings: UgnasSettings): Promise<{ enabled: boolean; port?: number; error?: string }> {
    if (!settings.webEnabled) {
      if (webServer) {
        await new Promise<void>((resolve) => webServer?.close(() => resolve()))
        webServer = undefined
        webPortInUse = undefined
        process.stdout.write('[ugnas] web (browser direct) stopped\n')
      }
      return { enabled: false }
    }
    const target = settings.webPort && settings.webPort > 0 ? settings.webPort : systemWebPort()
    if (!target) return { enabled: false, error: 'no_port_available' }
    if (webServer && webPortInUse === target) return { enabled: true, port: target }
    if (webServer) {
      await new Promise<void>((resolve) => webServer?.close(() => resolve()))
      webServer = undefined
      webPortInUse = undefined
    }
    const server = http.createServer((request, response) => {
      handle(request, response, 'web').catch((error) => fail(response, error))
    })
    try {
      await new Promise<void>((resolve, reject) => {
        server.once('error', reject)
        server.listen(target, '0.0.0.0', () => resolve())
      })
    } catch (error) {
      const code = errorCode(error)
      return { enabled: false, error: code === 'EADDRINUSE' ? 'port_in_use' : 'listen_failed' }
    }
    webServer = server
    webPortInUse = target
    process.stdout.write(`[ugnas] web (browser direct) listening on http://0.0.0.0:${target}\n`)
    return { enabled: true, port: target }
  }

  // 启动时按配置决定是否开启浏览器直连（默认关闭）
  const initial = readSettings(DATA_DIR)
  if (initial.webEnabled) await setWebAccess(initial)
}

main()
