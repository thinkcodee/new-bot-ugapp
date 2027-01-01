import fs from 'node:fs'
import path from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { app, BrowserWindow, ipcMain, session } from 'electron'
import { z } from 'zod'
import { createHandlers, type Handler } from '../../electron/handlers'
import { createStore } from '../../harness/store'
import { setLanguage } from '../../shared/language'
import { profiles, sampleCount } from './budget'
import measure from './measure.js?raw'

app.dock?.hide()
app
  .whenReady()
  .then(run)
  .then(
    () => app.exit(0),
    (error) => {
      console.error(error)
      app.exit(1)
    },
  )

async function run() {
  const profile = z.enum(Object.keys(profiles)).parse(process.env.PERF_PROFILE)
  const workload = Object.entries(profiles).find(([name]) => name === profile)?.[1]
  const home = path.resolve(__dirname, '..', profile)
  if (
    !workload ||
    home !== process.env.NEW_BOT_HOME ||
    path.resolve(app.getPath('userData')) !== path.join(home, 'profile')
  )
    throw new Error('Run npm run perf with an isolated test profile')
  setLanguage('zh')
  globalThis.fetch = async () => new Response('{}')
  session.defaultSession.webRequest.onBeforeRequest({ urls: ['http://*/*', 'https://*/*'] }, (_, done) =>
    done({ cancel: true }),
  )
  const dataDir = path.join(home, 'data')
  const store = createStore(path.join(dataDir, 'app.db'))
  try {
    const ids = store.get().roster
    if (ids.length !== workload.bots) throw new Error('Missing test bots')
    const win = new BrowserWindow({
      width: 1440,
      height: 900,
      show: false,
      titleBarStyle: 'hiddenInset',
      webPreferences: {
        preload: path.join(__dirname, 'preload.cjs'),
        sandbox: true,
        contextIsolation: true,
        nodeIntegration: false,
        backgroundThrottling: false,
      },
    })
    const { handlers } = createHandlers({
      store,
      home,
      dataDir,
      window: () => win,
      onLanguageChange: () => {},
      emit: (event) => win.webContents.send('app:event', event),
    })
    const reads = { fullReads: 0, pages: 0, maxPageEntries: 0, invalidPages: 0 }
    const allowed: Record<string, Handler> = {
      getLanguage: handlers.getLanguage,
      getSidebar: handlers.getSidebar,
      saveSidebar: handlers.saveSidebar,
      needsOnboarding: handlers.needsOnboarding,
      setDebug: handlers.setDebug,
      getLimits: handlers.getLimits,
      getOkrMode: handlers.getOkrMode,
      decisionCounts: handlers.decisionCounts,
      previews: handlers.previews,
      tasksAndRoutines: handlers.tasksAndRoutines,
      collaborations: handlers.collaborations,
      context: handlers.context,
      panel: handlers.panel,
      getModelServices: () => ({
        chat: { accountId: 'local', model: 'local' },
        accounts: [],
        searchProvider: null,
        tavily: null,
      }),
      checkForUpdate: () => ({ version: process.env.npm_package_version, isNewer: false, date: '', notes: '' }),
      history: (id) => {
        reads.fullReads++
        return handlers.history(id)
      },
      historyPage: (id, before) => {
        const page = handlers.historyPage(id, before)
        reads.pages++
        if (before !== undefined || !page.prior || page.entries.length !== 64) reads.invalidPages++
        reads.maxPageEntries = Math.max(reads.maxPageEntries, page.entries.length)
        return page
      },
    }
    for (const [name, handle] of Object.entries(allowed)) ipcMain.handle('app:' + name, (_, ...args) => handle(...args))
    const results = await measureSwitches(win, ids, reads)
    const report = { profile, workload, electron: process.versions.electron, ...results, ...reads }
    fs.writeFileSync(path.join(home, 'report.json'), JSON.stringify(report))
  } finally {
    store.close()
  }
}

async function measureSwitches(win: BrowserWindow, ids: string[], reads: { pages: number }) {
  const contents = win.webContents
  const evaluate = (script: string) => contents.executeJavaScript(script)
  contents.debugger.attach('1.3')
  const send = (method: string, parameters = {}) => contents.debugger.sendCommand(method, parameters)
  const open = () => win.loadFile(path.resolve(__dirname, '../renderer/index.html'))
  const cold: number[] = []
  const hot: number[] = []
  const input: number[] = []
  let longTasks = 0
  let maxNodes = 0

  async function click(id: string, text = '') {
    const point = await evaluate(`switchProbe.locate(${JSON.stringify(id)},${JSON.stringify(text)})`)
    await delay(45)
    await send('Input.dispatchMouseEvent', { ...point, type: 'mouseMoved' })
    await send('Input.dispatchMouseEvent', {
      ...point,
      type: 'mousePressed',
      button: 'left',
      buttons: 1,
      clickCount: 1,
    })
    await send('Input.dispatchMouseEvent', {
      ...point,
      type: 'mouseReleased',
      button: 'left',
      buttons: 0,
      clickCount: 1,
    })
    if (text) {
      await evaluate('switchProbe.focus()')
      await send('Input.insertText', { text })
    }
    await delay(120)
    const result = await evaluate('switchProbe.read()')
    maxNodes = Math.max(maxNodes, result.nodes)
    return result
  }

  async function memory() {
    await send('HeapProfiler.collectGarbage')
    const heap = await send('Runtime.getHeapUsage')
    const renderer = app.getAppMetrics().find((item) => item.pid === contents.getOSProcessId())
    return { heapBytes: heap.usedSize, workingSetKiB: renderer?.memory.workingSetSize }
  }

  await open()
  await evaluate(
    `localStorage.setItem('app:preferences','{"isDebug":true}');localStorage.setItem('app:panelOpen','false')`,
  )
  async function waitForFirstChat() {
    const marker = JSON.stringify('End of chat ' + ids[0] + ' done')
    for (let attempt = 0; attempt < 100; attempt++) {
      if (await evaluate(`document.querySelector('[data-testid=messages]')?.textContent.includes(${marker})`)) return
      await delay(100)
    }
    throw new Error('First chat did not load')
  }
  await waitForFirstChat()
  while (cold.length < sampleCount) {
    const beforeRestart = reads.pages
    await evaluate(`localStorage.setItem('app:botId', ${JSON.stringify(JSON.stringify(ids[0]))})`)
    await open()
    await waitForFirstChat()
    await delay(500)
    if (reads.pages !== beforeRestart + 1) throw new Error('Unexpected history prefetch on launch')
    await evaluate(measure)
    for (const id of ids.slice(1, 5)) {
      const previous = reads.pages
      cold.push((await click(id)).ready)
      if (reads.pages !== previous + 1)
        throw new Error(`Expected one page on first visit to ${id}, got ${reads.pages - previous}`)
    }
    if (cold.length < sampleCount) longTasks += await evaluate('switchProbe.longTasks()')
  }

  const before = reads.pages
  const startMemory = await memory()
  for (let index = 0; index < sampleCount; index++) hot.push((await click(ids[3 + (index % 2)])).ready)
  for (let index = 0; index < sampleCount; index++)
    input.push((await click(ids[3 + (index % 2)], index % 2 ? 'W' : 'K')).input)
  await delay(2000)
  const hotReads = reads.pages - before
  const fps = await evaluate('switchProbe.scroll()')
  await delay(200)
  longTasks += await evaluate('switchProbe.longTasks()')
  const endMemory = await memory()
  const samples = { cold, hot, input }
  return {
    fps,
    longTasks,
    hotReads,
    firstRoundMaxMs: Math.max(...cold.slice(0, 4)),
    samples,
    maxNodes,
    startMemory,
    endMemory,
  }
}
