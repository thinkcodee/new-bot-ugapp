import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { type BrowserWindow, dialog, Notification, shell } from 'electron'
import { z } from 'zod'
import type { Store } from '../harness/store'
import {
  BackupPassword,
  type BackupProgress,
  BackupTargetInput,
  type BackupView,
  LOCAL_BACKUP,
  previousBackupFolder,
  type SavedBackupTarget,
} from '../shared/backup'
import type { HarnessEvent, AppBridge } from '../shared/bridge'
import { newId } from '../shared/newId'
import { strings } from '../shared/strings'
import { KeyFile, keyFileOf, matchesDataKey, newDataKey, openKeyFile, PLAIN_CODEC, sealedCodec } from './backupCodec'
import {
  afterRun,
  type BackupSecrets,
  type BackupSettings,
  dueIds,
  openBackupSecrets,
  readBackupSettings,
  type SavedTarget,
  statusOf,
  toNotice,
  writeBackupSettings,
} from './backupSettings'
import {
  type BackupPlace,
  collectFiles,
  type HashCache,
  restoreSnapshot,
  SNAPSHOT,
  snapshotsOf,
  writeSnapshot,
} from './backupSnapshot'
import { type BackupStore, createFolderStore } from './backupStore'
import { checkBackup, DATABASE_FILE, importData, isInside } from './dataDir'
import { createDatabaseSnapshot } from './databaseSnapshot'
import type { Handler } from './handlers'
import { copyLocalBackups, removeCopiedBackups } from './localBackups'
import type { ChangeData } from './shutdown'
import { createObjectStore } from './objectStore'
import { createWebdavStore } from './webdavStore'

const BACKUPS_DIR = 'backups'
const KEY_FILE = 'key.json'
const FIRST_CHECK_MS = 2 * 60_000 // after launch, once the app has settled
const CHECK_EVERY_MS = 60 * 60_000
const PROGRESS_EVERY_MS = 250

const Source = z.string().min(1).max(100)
const SnapshotId = z.string().regex(SNAPSHOT)

interface Options {
  home: string
  dataDir: string
  appDir: string // the install folder, which the installer empties on uninstall
  store: Store
  emit: (event: HarnessEvent) => void
  window: () => BrowserWindow | null
  changeData: ChangeData
}

export function createBackups({ home, dataDir, appDir, store, emit, window, changeData }: Options) {
  let settings = readBackupSettings(home)
  writeBackupSettings(home, settings) // a first start keeps the id it just gave this computer
  const savedSecrets = openBackupSecrets(home)
  let secrets = savedSecrets.value
  if (
    secrets.dataKey !== null &&
    (!settings.keyFile || !matchesDataKey(settings.keyFile, Buffer.from(secrets.dataKey, 'base64')))
  )
    secrets = { ...secrets, dataKey: null }
  let progress: BackupProgress | null = null
  let running: Promise<void> | null = null
  let restoring: PromiseWithResolvers<void> | undefined
  let isMoving = false
  let progressShownAt = 0
  const hashes: HashCache = new Map()
  const stopping = new AbortController()
  const snapshot = createDatabaseSnapshot(path.join(dataDir, DATABASE_FILE))
  const isBusy = () => stopping.signal.aborted || isMoving || Boolean(running || restoring)

  const localDir = () => settings.localDir ?? path.join(home, BACKUPS_DIR)
  const isPreviousKey = (keyFile: KeyFile) => settings.previousKeySalts?.includes(keyFile.salt) ?? false
  const save = (next: BackupSettings) => {
    writeBackupSettings(home, next)
    settings = next
  }
  const saveSecrets = (next: BackupSecrets) => {
    savedSecrets.write(next)
    secrets = next
  }

  const view = (): BackupView => ({
    localDir: localDir(),
    local: viewOf(statusOf(settings, LOCAL_BACKUP)),
    targets: settings.targets.map((target) => ({ ...target, status: viewOf(statusOf(settings, target.id)) })),
    hasPassword: secrets.dataKey !== null,
    progress,
  })
  const publish = () => emit({ kind: 'backup', backup: view() })
  const showProgress = (next: BackupProgress, isFinal = false) => {
    progress = next
    if (!isFinal && Date.now() - progressShownAt < PROGRESS_EVERY_MS) return
    progressShownAt = Date.now()
    publish()
  }

  const targetOf = (id: string): SavedTarget => {
    const target = settings.targets.find((item) => item.id === id)
    if (!target) throw new Error(strings().backup.errors.unknownTarget)
    return target
  }
  const placeOf = (id: string): BackupPlace => {
    if (id === LOCAL_BACKUP) return { store: createFolderStore(localDir()), codec: PLAIN_CODEC }
    const target = targetOf(id)
    if (secrets.dataKey === null) throw new Error(strings().backup.errors.noDataKey)
    return {
      store: storeOf(target, secrets.passwords[id] ?? '', stopping.signal),
      codec: sealedCodec(Buffer.from(secrets.dataKey, 'base64')),
    }
  }

  async function backUp(ids: string[]) {
    const { signal } = stopping
    const percents = Object.fromEntries(ids.map((id) => [id, 0]))
    showProgress({ kind: 'backup', percents }, true)
    let workDir: string | undefined
    try {
      workDir = await fs.promises.mkdtemp(path.join(os.tmpdir(), 'new-bot-backup-'))
      const files = await collectFiles(snapshot.copyTo, dataDir, workDir, hashes, signal).catch((error) => {
        throw new Error(strings().backup.errors.collectFailed(messageOf(error)))
      })
      const at = Date.now()
      for (const id of ids) {
        if (signal.aborted) return
        let failure: string | null = null
        try {
          const place = placeOf(id)
          if (id !== LOCAL_BACKUP && settings.keyFile) await writeKeyFile(place.store, settings.keyFile)
          await writeSnapshot(
            place,
            files,
            at,
            { id: settings.computerId, name: os.hostname() },
            (percent) => {
              percents[id] = Math.min(percent, 99)
              showProgress({ kind: 'backup', percents: { ...percents } })
            },
            signal,
          )
        } catch (error) {
          if (signal.aborted) return
          failure = messageOf(error)
        }
        percents[id] = 100
        record(id, failure)
        showProgress({ kind: 'backup', percents: { ...percents } }, true)
      }
    } catch (error) {
      if (signal.aborted) return
      for (const id of ids) if (percents[id] !== 100) record(id, messageOf(error))
    } finally {
      if (workDir) await fs.promises.rm(workDir, { recursive: true, force: true }).catch(cleanupFailed)
      progress = null
      publish()
      if (!signal.aborted) notice()
    }
  }

  const record = (id: string, failure: string | null) =>
    save({
      ...settings,
      statuses: { ...settings.statuses, [id]: afterRun(statusOf(settings, id), Date.now(), failure) },
    })

  /** Backs up `ids` unless a backup, move or restore is running; a backup already running is waited for instead. */
  function run(ids: string[]): Promise<void> {
    if (isBusy() || ids.length === 0) return running ?? Promise.resolve()
    running = backUp(ids).finally(() => {
      running = null
    })
    return running
  }

  function notice() {
    const now = Date.now()
    const ids = toNotice(settings, now).filter(
      (id) => id === LOCAL_BACKUP || settings.targets.some((target) => target.id === id),
    )
    if (ids.length === 0 || !Notification.isSupported()) return
    const names = ids.map((id) =>
      id === LOCAL_BACKUP ? strings().backup.page.local : strings().backup.providers[targetOf(id).provider].name,
    )
    const shown = new Notification({
      title: strings().backup.notice.title,
      body: strings().backup.notice.body(strings().backup.page.names(names)),
    })
    shown.on('click', () => {
      const current = window()
      if (current?.isMinimized()) current.restore()
      current?.show()
      current?.focus()
      emit({ kind: 'open-settings', page: 'data' })
    })
    shown.show()
    save({
      ...settings,
      statuses: Object.fromEntries(
        Object.entries(settings.statuses).map(([id, status]) => [
          id,
          ids.includes(id) ? { ...status, noticedAt: now } : status,
        ]),
      ),
    })
  }

  async function saveTarget(input: BackupTargetInput, password: string | null): Promise<SavedBackupTarget> {
    const existing = input.id === null ? null : targetOf(input.id)
    const secret = input.secret || (existing ? (secrets.passwords[existing.id] ?? '') : '')
    if (!secret) throw new Error(strings().backup.errors.noSecret)
    savedSecrets.ensureWritable()
    const target: SavedTarget = {
      id: existing?.id ?? newId('backup-'),
      provider: input.provider,
      connection: input.connection,
      isPaused: existing?.isPaused ?? false,
    }
    const store = storeOf(target, secret)
    const theirs = await readKeyFile(store, settings.keyFile)
    if (!existing && !theirs) await checkPreviousFolder(target, secret)
    await store.check()
    let { dataKey } = secrets
    let { keyFile } = settings
    if (dataKey === null || keyFile === null) {
      const known = theirs && keyFile && isPreviousKey(theirs) ? keyFile : (theirs ?? keyFile)
      if (password === null) return { kind: 'needs-password', isNew: known === null }
      const opened = known
        ? { dataKey: await openKeyFile(known, password), keyFile: known }
        : await newDataKey(password)
      dataKey = opened.dataKey.toString('base64')
      keyFile = opened.keyFile
    }
    await writeKeyFile(store, keyFile)
    saveSecrets({ dataKey, passwords: { ...secrets.passwords, [target.id]: secret } })
    const targets = existing
      ? settings.targets.map((item) => (item.id === target.id ? target : item))
      : [...settings.targets, target]
    const statuses = existing
      ? { ...settings.statuses, [target.id]: { ...statusOf(settings, target.id), failure: null } }
      : settings.statuses
    save({ ...settings, keyFile, targets, statuses })
    publish()
    void run([target.id])
    return { kind: 'saved', backup: view() }
  }

  async function moveLocalDir(): Promise<string | null> {
    const words = strings().backup
    const options = {
      title: words.dialogs.movePick,
      buttonLabel: words.dialogs.movePickButton,
      properties: ['openDirectory' as const, 'createDirectory' as const],
    }
    const parent = window()
    const picked = parent ? await dialog.showOpenDialog(parent, options) : await dialog.showOpenDialog(options)
    const chosen = picked.canceled ? undefined : picked.filePaths[0]
    if (!chosen) return null
    if (isBusy()) throw new Error(words.errors.busy)
    const previous = localDir()
    const parentDir = fs.realpathSync.native(chosen)
    const source = fs.lstatSync(previous, { throwIfNoEntry: false })
    if (source && !source.isDirectory()) throw new Error(words.errors.unreadable)
    const current = source ? fs.realpathSync.native(previous) : previous
    const inside = (folder: string) => isInside(parentDir, folder) || isInside(folder, current)
    if (inside(fs.realpathSync.native(dataDir))) throw new Error(words.errors.insideData)
    if (inside(fs.realpathSync.native(appDir))) throw new Error(words.errors.insideApp)
    if (isInside(parentDir, current) || isInside(fs.realpathSync.native(home), current))
      throw new Error(words.errors.insideBackups)
    const target = path.join(chosen, words.folderName)
    const destination = path.join(parentDir, words.folderName)
    if (fs.lstatSync(destination, { throwIfNoEntry: false })) throw new Error(words.errors.folderExists(target))
    isMoving = true
    let staging: string | undefined
    try {
      staging = await fs.promises.mkdtemp(path.join(parentDir, '.moving-'))
      const copied = source ? await copyLocalBackups(current, staging) : []
      if (fs.lstatSync(destination, { throwIfNoEntry: false }) || fs.realpathSync.native(chosen) !== parentDir)
        throw new Error(words.errors.folderExists(target))
      fs.renameSync(staging, destination)
      staging = undefined
      save({ ...settings, localDir: target })
      if (copied.length) await removeCopiedBackups(current, copied).catch(cleanupFailed)
    } catch (error) {
      if (staging) await fs.promises.rm(staging, { recursive: true, force: true }).catch(cleanupFailed)
      throw new Error(words.errors.moveFailed(messageOf(error)))
    } finally {
      isMoving = false
    }
    publish()
    return target
  }

  async function writeKeyFile(store: BackupStore, keyFile: KeyFile) {
    const theirs = await readKeyFile(store, keyFile)
    // A different computer may have changed the password. Only replace a version this computer explicitly superseded.
    if (theirs && (theirs.salt === keyFile.salt || !isPreviousKey(theirs))) return
    await store.write(KEY_FILE, Buffer.from(JSON.stringify(keyFile, null, 2)))
  }

  async function changePassword(current: string, next: string) {
    if (!settings.keyFile || secrets.dataKey === null) throw new Error(strings().backup.errors.noDataKey)
    const dataKey = await openKeyFile(settings.keyFile, current)
    const keyFile = await keyFileOf(dataKey, next)
    const previousKeySalts = [...(settings.previousKeySalts ?? []), settings.keyFile.salt]
    save({ ...settings, keyFile, previousKeySalts })
    for (const target of settings.targets) {
      try {
        await writeKeyFile(placeOf(target.id).store, keyFile)
      } catch {
        // a place that cannot be reached now gets the new key file with its next backup
      }
    }
    publish()
  }

  async function restore(source: string, id: string) {
    if (isBusy()) throw new Error(strings().backup.errors.busy)
    const place = placeOf(source)
    const { signal } = stopping
    restoring = Promise.withResolvers<void>()
    let staging: string | undefined
    try {
      staging = await fs.promises.mkdtemp(path.join(os.tmpdir(), 'new-bot-restore-'))
      showProgress({ kind: 'restore', step: 'download', percent: 0 }, true)
      await restoreSnapshot(
        place,
        id,
        staging,
        (percent) => showProgress({ kind: 'restore', step: 'download', percent }),
        signal,
      )
      signal.throwIfAborted()
      checkBackup(staging, dataDir)
      showProgress({ kind: 'restore', step: 'replace', percent: 100 }, true)
    } catch (error) {
      if (staging) await fs.promises.rm(staging, { recursive: true, force: true }).catch(cleanupFailed)
      progress = null
      publish()
      if (signal.aborted) return
      throw error
    } finally {
      restoring.resolve()
      restoring = undefined
    }
    const sourceDir = staging
    await changeData(
      strings().backup.dialogs.restoreFailed,
      () => importData(store, home, dataDir, sourceDir),
      () => {
        try {
          fs.rmSync(sourceDir, { recursive: true, force: true })
        } catch (error) {
          cleanupFailed(error)
        }
      },
    )
  }

  const handlers = {
    getBackup: () => view(),
    runBackup: () =>
      run([LOCAL_BACKUP, ...settings.targets.filter((target) => !target.isPaused).map((target) => target.id)]),
    openBackupDir: async () => {
      await fs.promises.mkdir(localDir(), { recursive: true })
      const error = await shell.openPath(localDir())
      if (error) throw new Error(strings().backup.errors.cannotOpen(error))
    },
    moveBackupDir: () => moveLocalDir(),
    saveBackupTarget: (input, password) =>
      saveTarget(BackupTargetInput.parse(input), password === null ? null : BackupPassword.parse(password)),
    removeBackupTarget: (id) => {
      const target = targetOf(Source.parse(id))
      saveSecrets({
        ...secrets,
        passwords: Object.fromEntries(Object.entries(secrets.passwords).filter(([key]) => key !== target.id)),
      })
      save({
        ...settings,
        targets: settings.targets.filter((item) => item.id !== target.id),
        statuses: Object.fromEntries(Object.entries(settings.statuses).filter(([key]) => key !== target.id)),
      })
      publish()
      return view()
    },
    pauseBackupTarget: (id, isPaused) => {
      const target = targetOf(Source.parse(id))
      const paused = z.boolean().parse(isPaused)
      save({
        ...settings,
        targets: settings.targets.map((item) => (item.id === target.id ? { ...item, isPaused: paused } : item)),
      })
      publish()
      return view()
    },
    changeBackupPassword: (current, next) => changePassword(BackupPassword.parse(current), BackupPassword.parse(next)),
    backupSnapshots: (source) => snapshotsOf(placeOf(Source.parse(source)), settings.computerId),
    restoreBackup: (source, id) => restore(Source.parse(source), SnapshotId.parse(id)),
  } satisfies Partial<Record<keyof AppBridge, Handler>>

  return {
    handlers,
    stop() {
      stopping.abort()
      snapshot.stop()
      return running ?? restoring?.promise
    },
    /** Checks a while after launch, then every hour, for places due their backup of the day. */
    start() {
      const check = () => void run(dueIds(settings, Date.now()))
      setTimeout(check, FIRST_CHECK_MS)
      setInterval(check, CHECK_EVERY_MS)
    },
  }
}

const viewOf = ({ lastAt, failure }: ReturnType<typeof statusOf>) => ({ lastAt, failure })

const cleanupFailed = (error: unknown) => console.error('could not remove the temporary backup directory:', error)

function storeOf(
  target: Pick<SavedTarget, 'provider' | 'connection'>,
  secret: string,
  signal?: AbortSignal,
): BackupStore {
  const { connection } = target
  switch (connection.kind) {
    case 'webdav':
      return createWebdavStore(connection, secret, signal)
    case 'object-storage':
      return createObjectStore(target.provider, connection, secret, signal)
    default:
      return connection satisfies never
  }
}

const hasSnapshots = async (store: BackupStore) => (await store.list('snapshots')).some((name) => SNAPSHOT.test(name))

// WebDAV check() creates folders. This probe must stay read-only, even when access to the previous folder is denied.
async function checkPreviousFolder(target: SavedTarget, secret: string) {
  const folder = previousBackupFolder(target.provider, target.connection.folder)
  if (!folder) return
  const previous = storeOf({ provider: target.provider, connection: { ...target.connection, folder } }, secret)
  let hasBackups: boolean
  try {
    hasBackups = (await previous.read(KEY_FILE)) !== null || (await hasSnapshots(previous))
  } catch (error) {
    throw new Error(strings().backup.errors.cannotCheckPrevious(folder, messageOf(error)), { cause: error })
  }
  if (hasBackups) throw new Error(strings().backup.errors.previousFolder(folder))
}

async function readKeyFile(store: BackupStore, expected: KeyFile | null): Promise<KeyFile | null> {
  const text = await store.read(KEY_FILE)
  if (!text) {
    if (await hasSnapshots(store)) throw new Error(strings().backup.errors.missingKey)
    return null
  }
  let keyFile: KeyFile
  try {
    keyFile = KeyFile.parse(JSON.parse(text.toString('utf8')))
  } catch (error) {
    throw new Error(strings().backup.errors.unreadable, { cause: error })
  }
  if (expected && keyFile.keyId !== expected.keyId) throw new Error(strings().backup.errors.otherKey)
  return keyFile
}

const messageOf = (error: unknown) => (error instanceof Error ? error.message : String(error))
