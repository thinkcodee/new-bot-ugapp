// @vitest-environment node
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { expect, it, vi } from 'vitest'
import { createStore } from '../harness/store'
import { createHandlers } from './handlers'

vi.mock('electron', () => ({ app: { once: vi.fn() }, safeStorage: {}, Notification: { isSupported: () => false } }))
vi.mock('electron-updater', () => ({ autoUpdater: { on: vi.fn() } }))

it('skips file enumeration for chat while leaving the default panel complete', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'panels-'))
  const dataDir = path.join(home, 'data')
  const store = createStore(path.join(dataDir, 'app.db'))
  try {
    const { handlers, workspace } = createHandlers({
      home,
      dataDir,
      store,
      emit: () => {},
      window: () => null,
      onLanguageChange: () => {},
    })
    store.syncRoster([{ id: 'chief', name: 'CEO' }])
    workspace.write('note.md', 'saved')
    store.append('chief', { kind: 'file-edit', path: 'note.md', content: 'saved' })
    const reads = vi.spyOn(store, 'libraryWrites')
    const chat = handlers.panel('chief', 'chat')
    expect(reads).not.toHaveBeenCalled()
    const complete = handlers.panel('chief')
    expect(complete.library).toMatchObject([{ path: 'note.md' }])
    expect(chat).toEqual({ ...complete, library: [] })
    expect(() => handlers.panel('chief', 'unexpected')).toThrow()
  } finally {
    store.close()
    fs.rmSync(home, { recursive: true, force: true })
  }
})

it('limits desktop history to the previous page and rejects invalid cursors and bot ids', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'history-page-'))
  const dataDir = path.join(home, 'data')
  const store = createStore(path.join(dataDir, 'app.db'))
  try {
    const { handlers } = createHandlers({
      home,
      dataDir,
      store,
      emit: () => {},
      window: () => null,
      onLanguageChange: () => {},
    })
    for (let index = 0; index < 70; index++) store.append('chief', { kind: 'bot', text: String(index) })
    const reads = vi.spyOn(store, 'history')
    const page = handlers.historyPage('chief')
    expect(page.entries).toHaveLength(64)
    expect(handlers.historyPage('chief', page.prior?.beforeSeq).entries).toHaveLength(6)
    expect(reads).not.toHaveBeenCalled()
    for (const invalid of [0, -1, 1.5, '7', null]) expect(() => handlers.historyPage('chief', invalid)).toThrow()
    expect(() => handlers.historyPage('../chief')).toThrow()
  } finally {
    store.close()
    fs.rmSync(home, { recursive: true, force: true })
  }
})
