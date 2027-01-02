import { expect, it } from 'vitest'
import { safeStorage } from './electron-shim'

/**
 * UGOS 后端用 electron-shim 顶替 electron。上游的 mcpProtection 会检查
 * safeStorage.getSelectedStorageBackend() —— shim 里少了这个方法时，
 * 连接器添加 MCP 服务器会直接抛「无法保护或读取 MCP 配置」。
 */
it('reports an encryption backend the upstream protection accepts', () => {
  expect(safeStorage.isEncryptionAvailable()).toBe(true)
  expect(typeof safeStorage.getSelectedStorageBackend).toBe('function')
  expect(safeStorage.getSelectedStorageBackend()).not.toBe('basic_text')
})

it('seals and unseals a config with secrets', () => {
  const text = '{"mcpServers":{"github":{"command":"npx"}},"headers":{"Authorization":"Bearer secret"}}'
  const encoded = safeStorage.encryptString(text).toString('base64')
  expect(encoded).not.toContain('secret')
  expect(safeStorage.decryptString(Buffer.from(encoded, 'base64'))).toBe(text)
})
