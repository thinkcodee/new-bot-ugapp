// @vitest-environment node
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { promisify } from 'node:util'
import { app, shell } from 'electron'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { findPreviousInstallation, runningPreviousName } from './previousInstallation'

const run = vi.hoisted(() => vi.fn())
vi.mock('node:child_process', async () => {
  const { promisify } = await import('node:util')
  return { execFile: Object.assign(vi.fn(), { [promisify.custom]: run }) }
})
vi.mock('electron', () => ({
  app: { isPackaged: true, getPath: vi.fn() },
  shell: { trashItem: vi.fn() },
}))

let root: string
let current: string
let previous: string
let running: string
let previousSigner: string
let currentSigner: string
let verified: boolean
const executable = (bundle: string, name: string) => path.join(bundle, 'Contents', 'MacOS', name)

function bundleAt(bundle: string, name: string) {
  const file = executable(bundle, name)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, '')
}

beforeEach(() => {
  root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'previous-install-')))
  current = path.join(root, 'Applications', 'NewBot.app')
  previous = path.join(root, 'Applications', 'Nengyong Bot.app')
  bundleAt(current, 'NewBot')
  bundleAt(previous, 'Nengyong Bot')
  vi.spyOn(os, 'platform').mockReturnValue('darwin')
  vi.spyOn(os, 'homedir').mockReturnValue(root)
  vi.mocked(app.getPath).mockReturnValue(executable(current, 'NewBot'))
  running = ''
  previousSigner = 'TeamIdentifier=A123456789'
  currentSigner = previousSigner
  verified = true
  run.mockImplementation(async (file: string, args: string[]) => {
    if (file === '/bin/ps') return { stdout: running }
    if (file !== '/usr/bin/codesign') throw new Error(file)
    if (args.includes('--display')) return { stderr: args.includes(previous) ? previousSigner : currentSigner }
    if (!verified) throw Object.assign(new Error('invalid bundle'), { code: 1 })
    return {}
  })
})

afterEach(() => {
  vi.clearAllMocks()
  vi.restoreAllMocks()
  fs.rmSync(root, { recursive: true, force: true })
})

it('offers only the verified old app next to this installation and waits for confirmation', async () => {
  const offer = await findPreviousInstallation(root)
  expect(offer?.path).toBe(previous)
  expect(shell.trashItem).not.toHaveBeenCalled()
  expect(run).toHaveBeenCalledWith(
    '/usr/bin/codesign',
    expect.arrayContaining([
      '--verify',
      '--strict',
      '--deep',
      previous,
      expect.stringMatching(/identifier "com\.nengyongbot\.app".*info\[CFBundleExecutable\] = "Nengyong Bot"/),
    ]),
    expect.anything(),
  )
  await offer?.trash()
  expect(shell.trashItem).toHaveBeenCalledExactlyOnceWith(previous)
})

it('supports a pair of local ad hoc builds', async () => {
  previousSigner = 'Signature=adhoc\nTeamIdentifier=not set'
  currentSigner = previousSigner
  expect((await findPreviousInstallation(root))?.path).toBe(previous)
})

it('honors a pre-upgrade keep choice only for the beta app it referred to', async () => {
  fs.writeFileSync(path.join(root, 'keep-previous-app'), '')
  expect(await findPreviousInstallation(root)).toBeNull()
  const spaced = path.join(root, 'Applications', 'New Bot.app')
  bundleAt(spaced, 'New Bot')
  expect((await findPreviousInstallation(root))?.path).toBe(spaced)
})

it('remembers each verified app independently when both previous names are installed', async () => {
  const spaced = path.join(root, 'Applications', 'New Bot.app')
  bundleAt(spaced, 'New Bot')
  const first = await findPreviousInstallation(root)
  expect(first?.path).toBe(spaced)
  first?.keep()
  const second = await findPreviousInstallation(root)
  expect(second?.path).toBe(previous)
  second?.keep()
  expect(await findPreviousInstallation(root)).toBeNull()
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('checks the pre-1.0.4 copy and leaves it in place if it starts during confirmation', async () => {
  previous = path.join(root, 'Applications', 'New Bot.app')
  bundleAt(previous, 'New Bot')
  const offer = await findPreviousInstallation(root)
  expect(offer?.path).toBe(previous)
  expect(offer?.currentPath).toBe(current)
  expect(run).toHaveBeenCalledWith(
    '/usr/bin/codesign',
    expect.arrayContaining([
      previous,
      expect.stringMatching(/info\[CFBundleExecutable\] = "New Bot".*info\[CFBundleName\] = "New Bot"/),
    ]),
    expect.anything(),
  )
  running = executable(previous, 'New Bot')
  await expect(offer?.trash()).rejects.toThrow()
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('makes no cleanup offer after replacing a single NewBot.app in place', async () => {
  fs.rmSync(previous, { recursive: true })
  expect(await findPreviousInstallation(root)).toBeNull()
  expect(run).not.toHaveBeenCalled()
})

it('leaves NewBot.app alone when the running update retained the New Bot.app path', async () => {
  const retained = path.join(root, 'Applications', 'New Bot.app')
  bundleAt(retained, 'NewBot')
  vi.mocked(app.getPath).mockReturnValue(executable(retained, 'NewBot'))
  const offer = await findPreviousInstallation(root)
  expect(offer?.path).toBe(previous)
  expect(offer?.currentPath).toBe(retained)
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('does not offer an app signed by a different team', async () => {
  previousSigner = 'TeamIdentifier=B123456789'
  expect(await findPreviousInstallation(root)).toBeNull()
})

it('leaves a bundle with an invalid seal or user files alone', async () => {
  verified = false
  expect(await findPreviousInstallation(root)).toBeNull()
})

it('ignores an app on a mounted disk or in Downloads', async () => {
  vi.mocked(app.getPath).mockReturnValue(executable(path.join(root, 'Downloads', 'NewBot.app'), 'NewBot'))
  expect(await findPreviousInstallation(root)).toBeNull()
  expect(run).not.toHaveBeenCalled()
})

it('ignores another copy that retained the former bundle name', async () => {
  vi.mocked(app.getPath).mockReturnValue(executable(previous, 'NewBot'))
  expect(await findPreviousInstallation(root)).toBeNull()
})

it('never follows an application symlink', async () => {
  fs.renameSync(previous, previous + '.real')
  fs.symlinkSync(previous + '.real', previous, 'junction')
  expect(await findPreviousInstallation(root)).toBeNull()
})

it('never follows a symlink to another executable', async () => {
  const dir = path.join(previous, 'Contents', 'MacOS')
  fs.renameSync(dir, dir + '.real')
  fs.symlinkSync(dir + '.real', dir, 'junction')
  expect(await findPreviousInstallation(root)).toBeNull()
})

it('rejects a different app placed at the same path after the prompt opened', async () => {
  const offer = await findPreviousInstallation(root)
  fs.renameSync(previous, previous + '.real')
  bundleAt(previous, 'Nengyong Bot')
  await expect(offer?.trash()).rejects.toThrow()
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('checks the seal again at confirmation', async () => {
  const offer = await findPreviousInstallation(root)
  verified = false
  await expect(offer?.trash()).rejects.toThrow()
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('leaves the previous app in place if it is running at confirmation', async () => {
  const offer = await findPreviousInstallation(root)
  running = executable(previous, 'Nengyong Bot')
  await expect(offer?.trash()).rejects.toThrow()
  expect(shell.trashItem).not.toHaveBeenCalled()
})

it('detects only the full path of the old main executable', async () => {
  running = [executable(previous, 'NewBot'), executable(previous, 'Nengyong Bot Helper'), 'Nengyong Bot'].join('\n')
  expect(await runningPreviousName()).toBeUndefined()
  running += '\n/Applications/Nengyong Bot.app/Contents/MacOS/Nengyong Bot'
  expect(await runningPreviousName()).toBe('Nengyong Bot')
  running = '/Applications/New Bot.app/Contents/MacOS/New Bot'
  expect(await runningPreviousName()).toBe('New Bot')
  running = '/Applications/NewBot.app/Contents/MacOS/NewBot'
  expect(await runningPreviousName()).toBe('NewBot')
})

it('detects another NewBot process running under the old filename', async () => {
  running = '/Applications/New Bot.app/Contents/MacOS/NewBot'
  expect(await runningPreviousName()).toBe('New Bot')
})

it('does not report the current executable as an old app on a second launch', async () => {
  running = executable(current, 'NewBot')
  expect(await runningPreviousName()).toBeUndefined()
})

it('does not claim the previous app is running when a process check fails', async () => {
  run.mockRejectedValueOnce(new Error('unavailable'))
  expect(await runningPreviousName()).toBeUndefined()
})

it('skips process and installation checks off macOS', async () => {
  vi.spyOn(os, 'platform').mockReturnValue('linux')
  expect(await runningPreviousName()).toBeUndefined()
  expect(await findPreviousInstallation(root)).toBeNull()
  expect(run).not.toHaveBeenCalled()
})

async function signBundle(bundle: string, executableName: string, bundleName: string) {
  const { execFile } = await vi.importActual<typeof import('node:child_process')>('node:child_process')
  const execute = promisify(execFile)
  run.mockImplementation(execute)
  fs.copyFileSync('/usr/bin/true', executable(bundle, executableName))
  fs.writeFileSync(
    path.join(bundle, 'Contents', 'Info.plist'),
    `<plist version="1.0"><dict>
      <key>CFBundleExecutable</key><string>${executableName}</string>
      <key>CFBundleName</key><string>${bundleName}</string>
      <key>CFBundleIdentifier</key><string>com.nengyongbot.app</string>
      <key>CFBundlePackageType</key><string>APPL</string>
    </dict></plist>`,
  )
  await execute('/usr/bin/codesign', ['--force', '--sign', '-', bundle])
}

it.runIf(process.platform === 'darwin')(
  'checks the actual macOS seal before moving a bundle containing data',
  async () => {
    await signBundle(current, 'NewBot', 'NewBot')
    await signBundle(previous, 'Nengyong Bot', 'Nengyong Bot')
    const offer = await findPreviousInstallation(root)
    expect(offer?.path).toBe(previous)
    fs.writeFileSync(path.join(previous, 'Contents', 'MacOS', 'nengyongbot.db'), 'work')
    await expect(offer?.trash()).rejects.toThrow()
    expect(shell.trashItem).not.toHaveBeenCalled()
  },
)

it.runIf(process.platform === 'darwin').each(['New Bot', 'NewBot'])(
  'leaves a second modern build with executable %s at the original path alone',
  async (name) => {
    fs.rmSync(previous, { recursive: true })
    const spaced = path.join(root, 'Applications', 'New Bot.app')
    bundleAt(spaced, name)
    await signBundle(current, 'NewBot', 'NewBot')
    await signBundle(spaced, name, 'NewBot')
    expect(await findPreviousInstallation(root)).toBeNull()
    expect(shell.trashItem).not.toHaveBeenCalled()
  },
)
