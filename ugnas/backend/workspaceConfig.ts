/**
 * UGOS 应用的工作空间与 Web 浏览器访问配置。
 *
 * 工作空间（资料库根目录）默认是应用数据目录下的 `library/`；用户可以在应用里改选
 * 「已授权挂载的目录」（allow_add_access_path 授权后软链到 shared/ 下），让机器人直接读写
 * NAS 上的个人文件夹或共享文件夹。
 *
 * Web 浏览器访问默认**关闭**；用户在设置页开启时才监听指定端口，并可随时改端口（防冲突）。
 *
 * 配置保存在数据目录下的 JSON 文件里。工作空间改动需要重启应用生效；
 * Web 访问的开关与端口由应用在运行时直接应用，无需重启。
 */
import fs from 'node:fs'
import path from 'node:path'

const CONFIG_FILE = 'ugnas-settings.json'

export interface UgnasSettings {
  /** 工作空间根目录（绝对路径）；为空表示使用默认的 data/library。 */
  workspaceRoot?: string
  /** 是否开启浏览器直连访问；默认关闭。 */
  webEnabled?: boolean
  /** 浏览器直连使用的端口；0 表示由系统自动分配。 */
  webPort?: number
}

export function readSettings(dataDir: string): UgnasSettings {
  try {
    const raw = fs.readFileSync(path.join(dataDir, CONFIG_FILE), 'utf8')
    const parsed: unknown = JSON.parse(raw)
    if (parsed && typeof parsed === 'object') {
      const settings: UgnasSettings = {}
      if ('workspaceRoot' in parsed) {
        const value: unknown = parsed.workspaceRoot
        if (typeof value === 'string' && value.trim()) settings.workspaceRoot = value.trim()
      }
      if ('webEnabled' in parsed) {
        const value: unknown = parsed.webEnabled
        if (typeof value === 'boolean') settings.webEnabled = value
      }
      if ('webPort' in parsed) {
        const value: unknown = parsed.webPort
        if (typeof value === 'number' && Number.isInteger(value) && value >= 0 && value < 65536)
          settings.webPort = value
      }
      return settings
    }
  } catch {
    // 配置不存在或损坏时用默认值
  }
  return {}
}

export function writeSettings(dataDir: string, settings: UgnasSettings): void {
  fs.mkdirSync(dataDir, { recursive: true })
  fs.writeFileSync(path.join(dataDir, CONFIG_FILE), `${JSON.stringify(settings, null, 2)}\n`, 'utf8')
}
