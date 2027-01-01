import { execFile } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { promisify } from 'node:util'
import { app, shell } from 'electron'
import { APP_ID, APP_NAME, LEGACY_NAME, PREVIOUS_NAMES } from '../shared/appIdentity'
import { exists } from './upgradeRecord'

const run = promisify(execFile)
// Squirrel can keep the old .app filename while replacing the executable.
const CURRENT_BUNDLE_NAMES = [APP_NAME, PREVIOUS_NAMES[0]] as const

export async function findPreviousInstallation(home: string) {
  if (os.platform() !== 'darwin' || !app.isPackaged) return null
  const exe = app.getPath('exe')
  const current = ['/Applications', path.join(os.homedir(), 'Applications')]
    .flatMap((folder) => CURRENT_BUNDLE_NAMES.map((name) => path.join(folder, name + '.app')))
    .find((bundle) => exe === path.join(bundle, 'Contents', 'MacOS', APP_NAME))
  if (!current || fs.realpathSync(exe) !== exe) return null
  for (const name of PREVIOUS_NAMES) {
    const previous = path.join(path.dirname(current), name + '.app')
    if (previous === current) continue
    const kept = path.join(home, name === LEGACY_NAME ? 'keep-previous-app' : `keep-previous-app-${name}`)
    if (exists(kept)) continue
    const identity = bundleIdentity(previous, name)
    if (!identity) continue

    const canTrash = async () => {
      if (bundleIdentity(previous, name) !== identity) return false
      if (!(await matchesInstallation(previous, current, name))) return false
      const processes = await executablePaths()
      return (
        !processes.some((file) => file.startsWith(previous + path.sep)) && bundleIdentity(previous, name) === identity
      )
    }

    if (!(await canTrash())) return null
    return {
      name,
      path: previous,
      currentPath: current,
      keep() {
        fs.writeFileSync(kept, '', { flag: 'wx' })
      },
      async trash() {
        if (!(await canTrash())) throw new Error('Previous installation changed or in use')
        await shell.trashItem(previous)
      },
    }
  }
  return null
}

export async function runningPreviousName() {
  if (os.platform() !== 'darwin') return
  try {
    const exe = app.getPath('exe')
    const others = (await executablePaths()).filter((file) => file !== exe)
    const isRunning = (bundle: string, executable: string) =>
      others.some((file) => file.endsWith(`/${bundle}.app/Contents/MacOS/${executable}`))
    return (
      CURRENT_BUNDLE_NAMES.find((name) => isRunning(name, APP_NAME)) ??
      PREVIOUS_NAMES.find((name) => isRunning(name, name))
    )
  } catch {
    // A failed process query cannot identify the owner of Electron's single-instance lock.
    return
  }
}

function bundleIdentity(bundle: string, name: string) {
  const stat = fs.lstatSync(bundle, { throwIfNoEntry: false, bigint: true })
  if (!stat?.isDirectory()) return null
  const exe = path.join(bundle, 'Contents', 'MacOS', name)
  if (!fs.lstatSync(exe, { throwIfNoEntry: false })?.isFile() || fs.realpathSync(exe) !== exe) return null
  return `${stat.dev}:${stat.ino}:${stat.ctimeNs}`
}

async function matchesInstallation(previous: string, current: string, name: string) {
  try {
    const [oldTeam, newTeam] = await Promise.all([signer(previous), signer(current)])
    if (!oldTeam || oldTeam !== newTeam) return false
    // A strict seal also rejects user data added to the bundle.
    const requirement = [
      `identifier "${APP_ID}"`,
      `info[CFBundleExecutable] = "${name}"`,
      `info[CFBundleName] = "${name}"`,
    ]
    if (oldTeam !== 'adhoc') requirement.push('anchor apple generic', `certificate leaf[subject.OU] = "${oldTeam}"`)
    await run('/usr/bin/codesign', ['--verify', '--strict', '--deep', '-R=' + requirement.join(' and '), previous], {
      timeout: 15_000,
    })
    return true
  } catch (error) {
    if (error instanceof Error && 'code' in error && typeof error.code === 'number') return false
    throw error
  }
}

async function signer(bundle: string) {
  const { stderr } = await run('/usr/bin/codesign', ['--display', '--verbose=2', bundle], { timeout: 5_000 })
  if (/^Signature=adhoc$/m.test(stderr)) return 'adhoc'
  return /^TeamIdentifier=([A-Z0-9]+)$/m.exec(stderr)?.[1]
}

async function executablePaths() {
  const { stdout } = await run('/bin/ps', ['-axww', '-o', 'comm='], { timeout: 3_000 })
  return stdout.split('\n')
}
