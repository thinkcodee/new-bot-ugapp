/**
 * UGOS 应用的工作空间与 Web 端口配置。
 *
 * 工作空间（资料库根目录）默认是应用数据目录下的 `library/`；用户可以在应用里改选
 * 「已授权挂载的目录」（allow_add_access_path 授权后软链到 shared/ 下），让机器人直接读写
 * NAS 上的个人文件夹或共享文件夹。
 *
 * 配置保存在数据目录下的 JSON 文件里，改动后需要重启应用生效。
 */
import fs from 'node:fs'
import path from 'node:path'

const CONFIG_FILE = 'ugnas-settings.json'

export interface UgnasSettings {
  /** 工作空间根目录（绝对路径）；为空表示使用默认的 data/library。 */
  workspaceRoot?: string
}

export function readSettings(dataDir: string): UgnasSettings {
  try {
    const raw = fs.readFileSync(path.join(dataDir, CONFIG_FILE), 'utf8')
    const parsed: unknown = JSON.parse(raw)
    if (parsed && typeof parsed === 'object' && 'workspaceRoot' in parsed) {
      const value: unknown = parsed.workspaceRoot
      if (typeof value === 'string' && value.trim()) return { workspaceRoot: value.trim() }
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
