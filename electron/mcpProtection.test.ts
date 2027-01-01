// @vitest-environment node
import { safeStorage } from 'electron'
import { afterEach, expect, it, vi } from 'vitest'
import { strings } from '../shared/strings'
import { mcpProtection } from './mcpProtection'

vi.mock('electron', () => ({
  safeStorage: {
    isEncryptionAvailable: vi.fn(() => true),
    getSelectedStorageBackend: vi.fn(() => 'gnome_libsecret'),
    encryptString: vi.fn((text: string) => Buffer.from('sealed:' + text)),
    decryptString: vi.fn((data: Buffer) => data.toString().slice(7)),
  },
}))

afterEach(() => {
  vi.resetAllMocks()
})

it('uses the system store to seal and unseal MCP settings', () => {
  const encoded = mcpProtection.seal('data')
  expect(safeStorage.encryptString).toHaveBeenCalledWith('data')
  expect(mcpProtection.unseal(encoded)).toBe('data')
  expect(safeStorage.decryptString).toHaveBeenCalledWith(Buffer.from('sealed:data'))
})

it('does not expose credential store errors or store plaintext when locked', () => {
  const message = strings().harness.mcp.protection
  vi.mocked(safeStorage.isEncryptionAvailable).mockReturnValueOnce(false)
  expect(() => mcpProtection.seal('text')).toThrow(message)
  expect(safeStorage.encryptString).not.toHaveBeenCalled()
  vi.mocked(safeStorage.decryptString).mockImplementationOnce(() => {
    throw new Error('private details')
  })
  expect(() => mcpProtection.unseal('broken')).toThrow(message)
})

it('refuses the Linux plaintext fallback', () => {
  const platform = process.platform
  try {
    Object.defineProperty(process, 'platform', { value: 'linux' })
    vi.mocked(safeStorage.getSelectedStorageBackend).mockReturnValue('basic_text')
    expect(() => mcpProtection.seal('text')).toThrow(strings().harness.mcp.protection)
    expect(safeStorage.encryptString).not.toHaveBeenCalled()
  } finally {
    Object.defineProperty(process, 'platform', { value: platform })
  }
})
