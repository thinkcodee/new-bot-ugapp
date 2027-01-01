import { safeStorage } from 'electron'
import type { McpProtection } from '../harness/mcp'
import { strings } from '../shared/strings'

function useKeychain(operation: () => string) {
  try {
    if (
      safeStorage.isEncryptionAvailable() &&
      (process.platform !== 'linux' || safeStorage.getSelectedStorageBackend() !== 'basic_text')
    )
      return operation()
  } catch {
    // System errors can contain details of the credential store.
  }
  throw new Error(strings().harness.mcp.protection)
}

export const mcpProtection: McpProtection = {
  seal: (text) => useKeychain(() => safeStorage.encryptString(text).toString('base64')),
  unseal: (encoded) => useKeychain(() => safeStorage.decryptString(Buffer.from(encoded, 'base64'))),
}
