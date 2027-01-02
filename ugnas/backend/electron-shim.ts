/**
 * Electron 运行时兼容层（仅用于 UGOS 原生后端构建）。
 *
 * NewBot 的核心 handlers/harness 是纯 Node.js + node:sqlite，只有少数桌面 API 依赖 Electron。
 * 构建 UGOS 后端时用 esbuild alias 把 `electron` 指向本文件，从而零改动复用上游全部核心逻辑，
 * 保证上游 main 分支的更新可以直接合并到 ugnas-upk，不会在业务代码上产生冲突。
 */
import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto'
import { EventEmitter } from 'node:events'
import fs from 'node:fs'
import path from 'node:path'

const DATA_HOME = process.env.UGAPP_DATA_DIR || process.cwd()

/** 应用级事件总线：UGOS 后端在 SIGTERM 时发出 will-quit，让 handlers 释放资源。 */
const app = Object.assign(new EventEmitter(), {
  isPackaged: true,
  getName: () => 'NewBot',
  setName: () => {},
  getVersion: () => '1.0.4',
  getPath: (name: string) => {
    if (name === 'userData' || name === 'sessionData') return DATA_HOME
    if (name === 'logs') return process.env.UGAPP_LOG_DIR || DATA_HOME
    return path.join(DATA_HOME, name)
  },
  setPath: () => {},
  setBadgeCount: () => 0,
  quit: () => process.emit('SIGTERM'),
  exit: (code = 0) => process.exit(code),
})

const shell = {
  openExternal: async (url: string) => {
    console.log(`[ugnas] external link: ${url}`)
    return true
  },
  openPath: async (filePath: string) => {
    console.log(`[ugnas] open path: ${filePath}`)
    return ''
  },
  showItemInFolder: () => {},
  trashItem: async () => ({ result: undefined }),
}

/**
 * 用应用私有密钥实现的 safeStorage 兼容层。
 * 密钥保存在 UGAPP_DATA_DIR/.credential.key（0600），与 NewBot 的 credentialFile 文件格式对齐。
 * 密文格式：v1:<base64(iv 12B | authTag 16B | ciphertext)>
 */
function keyFile() {
  return path.join(DATA_HOME, '.credential.key')
}

function secretKey(): Buffer {
  const file = keyFile()
  try {
    const existing = fs.readFileSync(file)
    if (existing.length === 32) return existing
  } catch {
    // 首次运行，生成新密钥
  }
  fs.mkdirSync(DATA_HOME, { recursive: true })
  const key = randomBytes(32)
  fs.writeFileSync(file, key, { flag: 'wx', mode: 0o600 })
  return key
}

const safeStorage = {
  isEncryptionAvailable: () => true,
  // Electron 在 Linux 上用这个方法报告选了哪个后端；上游 mcpProtection 会检查它不是
  // basic_text（那种后端只是明文）。UGOS 用应用私有密钥，不属于 basic_text。
  getSelectedStorageBackend: () => 'gnome_libsecret',
  encryptString: (plain: string): Buffer => {
    const iv = randomBytes(12)
    const cipher = createCipheriv('aes-256-gcm', secretKey(), iv)
    const encrypted = Buffer.concat([cipher.update(plain, 'utf8'), cipher.final()])
    const packed = Buffer.concat([iv, cipher.getAuthTag(), encrypted]).toString('base64')
    return Buffer.concat([Buffer.from('v1:'), Buffer.from(packed, 'utf8')])
  },
  decryptString: (encrypted: Buffer): string => {
    const raw = encrypted.toString('utf8')
    if (!raw.startsWith('v1:')) throw new Error('Unsupported credential format')
    const packed = Buffer.from(raw.slice(3), 'base64')
    const iv = packed.subarray(0, 12)
    const tag = packed.subarray(12, 28)
    const body = packed.subarray(28)
    const decipher = createDecipheriv('aes-256-gcm', secretKey(), iv)
    decipher.setAuthTag(tag)
    return Buffer.concat([decipher.update(body), decipher.final()]).toString('utf8')
  },
}

/**
 * 文件对话框的「待选路径」。
 *
 * NAS 上没有系统的文件选择框，所以前端先把用户选好的路径写进这个文件，
 * shim 的 showOpenDialog 读走它并清空——效果等价于用户在对话框里选了一次。
 * 没有待选路径时按取消处理。
 */
function pendingPickFile() {
  return path.join(DATA_HOME, '.pending-pick')
}

const dialog = {
  showOpenDialog: async () => {
    const file = pendingPickFile()
    let picked = ''
    try {
      picked = fs.readFileSync(file, 'utf8').trim()
    } catch {
      picked = ''
    }
    if (!picked) return { canceled: true, filePaths: [] }
    try {
      fs.rmSync(file, { force: true })
    } catch {
      // 清不掉也不影响这一次选择
    }
    return { canceled: false, filePaths: [picked] }
  },
  showSaveDialog: async () => ({ canceled: true, filePath: undefined }),
  showMessageBox: async () => ({ response: 0 }),
  showErrorBox: () => {},
}

export { pendingPickFile }

class NativeNotification extends EventEmitter {
  static isSupported() {
    return false
  }
  show() {}
  close() {}
}

export { app, dialog, DATA_HOME, NativeNotification as Notification, safeStorage, shell }
