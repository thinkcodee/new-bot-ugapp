import { useEffect, useEffectEvent, useReducer, useRef, useState } from 'react'
import type { Bot, SectionByName } from '../shared/bot'
import type { Collaboration } from '../shared/collaboration'
import type { Trace } from '../shared/debug'
import { type Entry, type HarnessEvent, type LibraryItem, type AppBridge, isUnfinished } from '../shared/bridge'
import { pendingDecisions } from '../shared/decisions'
import { isDutyRequest } from '../shared/duty'
import { BYTES_PER_MB, DEFAULT_LIMITS, type Limits, MESSAGE_MAX_CHARS } from '../shared/limits'
import type { SidebarState } from '../shared/sidebar'
import { createChatHistories, decisionEntries } from './chatHistories'
import { decisionKey } from './decisionKey'
import { EMPTY_THREAD, harnessState } from './harnessState'
import type { Tasks } from './TasksContext'
import { ipcErrorMessage } from './ipcErrorMessage'
import { type Drafts, dropQuotes } from './chat/drafts'
import { createSendQueue } from './chat/sendQueue'
import { createStreamedReplies } from './chat/streamedReplies'
import { createDebugContext } from './island/debugContext'
import type { TaskRef } from './NavigationContext'
import { strings } from '../shared/strings'

const CONTEXT_DELAY_MS = 300
const GAUGE_REFRESH_DELAY_MS = 1200

interface PanelRead {
  scope: 'chat' | 'full'
  reading?: Promise<LibraryItem[] | undefined>
}

interface Options {
  activeId: string
  isPanelOpen: boolean
  viewedTask: TaskRef | null
  drafts: Drafts
  sidebar: SidebarState
  canSave: boolean // false until the onboarding has hired: quitting before that brings it back
  isDebug: boolean // the harness reports contexts and runs only while it is on
  onBotCreated: (bot: Bot) => void
  onBotRenamed: (botId: string, name: string) => void
  onBotMoved: (botId: string, section: SectionByName | undefined) => void
  onBotDismissed: (botId: string) => void
  onEntry: (botId: string, entry: Entry, before: Entry[]) => void // before: that bot's entries until this one
  onBusy: (botId: string, busy: boolean) => void
  onTrace: (botId: string, trace: Trace, before: Trace | undefined) => void // before: the last report of the same run
  onOpenBot: (botId: string) => void
  onRoutines: (botId: string, routineIds: string[], before: string[]) => void
}

/** The bots behind the bridge: per-bot threads kept up to date by its events, and saving the sidebar. */
export function useHarness(bridge: AppBridge, options: Options) {
  const [threads, dispatch] = useReducer(harnessState, {})
  const [limits, setLimits] = useState(DEFAULT_LIMITS)
  const [isOkrOn, setIsOkrOn] = useState(false)
  const [streamedReplies] = useState(createStreamedReplies)
  const [debugContext] = useState(createDebugContext)
  const [collaborations, setCollaborations] = useState<{ botId: string; items: Collaboration[] }>()
  const currentRead = useRef<Promise<Collaboration[]>>(null)
  const readCollaborations = useEffectEvent((botId: string) => {
    const read = bridge.collaborations?.(botId)
    if (!read) return
    currentRead.current = read
    read.then(
      (items) => {
        if (currentRead.current === read) setCollaborations(items.length ? { botId, items } : undefined)
      },
      (error) => {
        if (currentRead.current === read) report(strings().collaboration.read, error)
      },
    )
  })
  const [sendQueue] = useState(createSendQueue)
  const [histories] = useState(() => createChatHistories(dispatch))
  const panelReads = useRef(new Map<string, PanelRead>())
  const processReads = useRef(new Map<string, { hasUpdate: boolean; isCheckingEnd: boolean }>())
  // by botId#seq, the last ignoreAsk call: the next one waits for it, so an undo never reaches the harness before the ignore
  const ignoreCalls = useRef(new Map<string, Promise<boolean>>())

  // failures with no bot of their own are shown in the conversation that is open
  const reportFailure = (what: string, error: unknown) =>
    dispatch({ kind: 'error', botId: options.activeId, message: failureOf(what, error) })
  const report = useEffectEvent(reportFailure)
  const saveSidebar = useEffectEvent(async (sidebar: SidebarState) =>
    (await bridge.saveSidebar(sidebar)).forEach(options.onBotCreated),
  )
  const entriesSinceRender = new Map<string, Entry[]>()
  const onEvent = useEffectEvent((event: HarnessEvent) => {
    switch (event.kind) {
      case 'collaborations':
        if (event.botId === options.activeId) readCollaborations(event.botId)
        return
      case 'busy':
        dispatch({ ...event, since: Date.now(), draw: Math.random() })
        return options.onBusy(event.botId, event.busy)
      case 'entry': {
        const { botId, entry } = event
        const entries = threads[botId]?.entries ?? []
        const pending = entriesSinceRender.get(botId) ?? []
        options.drafts.recorded(botId, entry)
        options.onEntry(botId, entry, pending.length ? entries.concat(pending) : entries)
        entriesSinceRender.set(botId, [...pending, entry])
        dispatch(event)
        return histories.changed(event)
      }
      case 'deleted': {
        histories.changed(event)
        options.drafts.dropAnswers(event.botId, event.seqs)
        options.drafts.edit(event.botId, dropQuotes(event.seqs))
        sendQueue.dropQuotes(event.botId, event.seqs)
        return dispatch(event)
      }
      case 'routine-reviews':
      case 'unignored':
        histories.changed(event)
        return dispatch(event)
      case 'trace':
        options.onTrace(
          event.botId,
          event.trace,
          threads[event.botId]?.traces.find((known) => known.id === event.trace.id),
        )
        return dispatch(event)
      case 'bot-created':
        return options.onBotCreated(event.bot)
      case 'bot-renamed':
        return options.onBotRenamed(event.botId, event.name)
      case 'bot-moved':
        return options.onBotMoved(event.botId, event.section)
      case 'bot-dismissed':
        return options.onBotDismissed(event.botId)
      case 'open-bot':
        return options.onOpenBot(event.botId)
      case 'okr-mode':
        return setIsOkrOn(event.isOn)
      case 'streaming':
        if (streamedReplies.set(event.botId, event.text)) dispatch(event)
        return
      case 'task-process': {
        const request = processReads.current.get(event.process.taskId)
        if (request && event.botId === options.viewedTask?.botId) request.hasUpdate = true
        return dispatch(event)
      }
      case 'routines':
        options.onRoutines(
          event.botId,
          event.routines.map((routine) => routine.id),
          (threads[event.botId]?.panel.routines ?? []).map((routine) => routine.id),
        )
        return dispatch(event)
      case 'error':
      case 'queued':
      case 'activity':
      case 'flows':
      case 'duty':
      case 'skills':
      case 'mini-apps':
      case 'mini-app-data':
      case 'library':
      case 'tasks':
      case 'decisions':
      case 'models':
        return dispatch(event)
      case 'context':
        return debugContext.update(event.botId, event.context)
      case 'open-settings':
      case 'update-progress':
      case 'update-error':
      case 'backup':
        return
      default:
        return event satisfies never
    }
  })

  useEffect(() => {
    if (!options.canSave) return
    saveSidebar(options.sidebar).catch((error) => report(strings().app.failures.saveSidebar, error))
  }, [options.sidebar, options.canSave])

  const visitChat = useEffectEvent((botId: string) => {
    const thread = threads[botId]
    // Let a returning chat paint its saved tail before IPC and rendering the full transcript compete for the frame.
    const hasPreview = thread?.historyStats && thread.entries.length
    histories.visit(
      botId,
      hasPreview ? (id) => afterPaint().then(() => bridge.history(id)) : bridge.history,
      bridge.historyPage,
    )
    readCollaborations(botId)
  })
  useEffect(() => {
    visitChat(options.activeId)
  }, [options.activeId])

  function readPanel(botId: string, scope: 'chat' | 'full') {
    const current = panelReads.current.get(botId)
    if (current?.scope === 'full' || current?.scope === scope) return current.reading
    const request: PanelRead = { scope }
    panelReads.current.set(botId, request)
    const read = scope === 'chat' ? bridge.panel(botId, scope) : bridge.panel(botId)
    request.reading = read.then(
      (panel) => {
        dispatch({ kind: 'panel', botId, panel: scope === 'chat' ? { ...panel, library: undefined } : panel })
        request.reading = undefined
        return panel.library
      },
      (error) => {
        if (panelReads.current.get(botId) !== request) return undefined
        panelReads.current.delete(botId)
        dispatch({ kind: 'error', botId, message: failureOf(strings().app.failures.readPanel, error) })
        return undefined
      },
    )
    return request.reading
  }

  const loadPanel = useEffectEvent(readPanel)
  useEffect(() => {
    loadPanel(options.activeId, options.isPanelOpen ? 'full' : 'chat')
  }, [options.activeId, options.isPanelOpen])

  useEffect(() => {
    bridge.setDebug(options.isDebug).catch((error) => report(strings().app.failures.switchDebug, error))
  }, [bridge, options.isDebug])

  useEffect(() => {
    if (!options.isDebug) return debugContext.clear()
    const botId = options.activeId
    const stop = debugContext.watch(botId, bridge.context, (error) => report(strings().app.failures.readContext, error))
    const delay = debugContext.of(botId) ? GAUGE_REFRESH_DELAY_MS : CONTEXT_DELAY_MS
    const timer = window.setTimeout(() => debugContext.load(botId), delay)
    return () => {
      window.clearTimeout(timer)
      stop()
    }
  }, [bridge, debugContext, options.activeId, options.isDebug])

  useEffect(() => {
    bridge.previews().then(
      (previews) => dispatch({ kind: 'previews', previews }),
      (error) => report(strings().app.failures.readPreviews, error),
    )
    bridge.tasksAndRoutines().then(
      (byBot) => dispatch({ kind: 'tasks-and-routines', byBot }),
      (error) => report(strings().app.failures.readTasks, error),
    )
    bridge.decisionCounts().then(
      (counts) => dispatch({ kind: 'decision-counts', counts }),
      (error) => report(strings().app.failures.readDecisions, error),
    )
    bridge.getLimits().then(setLimits, (error) => report(strings().app.failures.readLimits, error))
    bridge.getOkrMode().then(setIsOkrOn, (error) => report(strings().app.failures.readOkrMode, error))
    return bridge.onEvent((event) => onEvent(event))
  }, [bridge])

  const viewed = options.isPanelOpen && options.viewedTask?.botId === options.activeId ? options.viewedTask : null
  const session = viewed && threads[viewed.botId]?.taskSession
  const recent = viewed && threads[viewed.botId]?.panel.tasks
  useEffect(() => {
    if (!viewed) return
    const reads = processReads.current
    dispatch({ kind: 'view-task', ...viewed })
    return () => {
      reads.clear()
      dispatch({ kind: 'view-task', botId: viewed.botId, taskId: null })
    }
  }, [viewed])

  useEffect(() => {
    if (!viewed || session?.taskId !== viewed.taskId) return
    const { botId } = viewed
    const reads = processReads.current
    const ids = new Set([viewed.taskId, ...session.tasks.map((task) => task.id)])
    for (const id of reads.keys()) if (!ids.has(id)) reads.delete(id)
    for (const taskId of ids) {
      const known = session.tasks.find((task) => task.id === taskId)
      const isCheckingEnd = Boolean(known && isUnfinished(known) && !recent?.some((task) => task.id === taskId))
      const previous = reads.get(taskId)
      if (previous && (!isCheckingEnd || previous.isCheckingEnd)) {
        previous.isCheckingEnd = isCheckingEnd
        continue
      }
      const request = { hasUpdate: false, isCheckingEnd }
      reads.set(taskId, request)
      bridge.taskProcess(botId, taskId).then(
        (view) => {
          if (!view || reads.get(taskId) !== request) return
          dispatch({ kind: 'task-read', botId, task: view.task, process: request.hasUpdate ? null : view.process })
        },
        (error) => {
          if (reads.get(taskId) !== request) return
          dispatch({ kind: 'error', botId, message: failureOf(strings().app.failures.readTaskProcess, error) })
        },
      )
    }
  }, [bridge, viewed, session, recent])

  const stopTask = (botId: string, taskId: string) => {
    bridge.stopTask(botId, taskId).catch((error) => reportFailure(strings().app.failures.stopTask, error))
  }

  return {
    loadEarlier: (through?: number) => histories.earlier(options.activeId, through),
    loadLibrary: () => readPanel(options.activeId, 'full'),
    thread: (botId: string) => threads[botId] ?? EMPTY_THREAD,
    tasks: {
      taskOf: (botId, taskId) => {
        const thread = threads[botId] ?? EMPTY_THREAD
        const task = thread.panel.tasks.find((task) => task.id === taskId)
        if (task) return task
        const past = thread.taskSession?.tasks.find((task) => task.id === taskId)
        return past && !thread.taskSession?.taskId && isUnfinished(past) ? undefined : past
      },
      processOf: (botId, taskId) => threads[botId]?.processes[taskId],
      collaborations: collaborations?.botId === options.activeId ? collaborations.items : undefined,
      answerCollaboration: bridge.answerCollaboration,
      async answerTaskOffer(botId, seq, offer, isAccepted) {
        const saved = await bridge.answerTaskOffer(botId, seq, offer, isAccepted)
        if (saved?.length) dispatch({ kind: 'recovered-task', botId, entries: saved })
      },
      taskConclusion: bridge.taskConclusion,
      reviewRoutineReports: bridge.reviewRoutineReports,
      mainModel: (threads[options.activeId] ?? EMPTY_THREAD).panel.models.main,
      runningLimit: limits.runningTasks,
      stop: stopTask,
      amend: bridge.amendTask,
    } satisfies Tasks,
    streamedReplies,
    debugContext,
    reportFailure,
    limits,
    saveLimits: async (next: Limits) => setLimits(await bridge.setLimits(next)),
    isOkrOn,
    saveOkrMode: (isOn: boolean) => bridge.setOkrMode(isOn), // the okr-mode event it sends turns isOkrOn
    setRoutineEnabled(botId: string, routineId: string, isEnabled: boolean) {
      bridge.setRoutineEnabled(botId, routineId, isEnabled).catch((error) =>
        dispatch({
          kind: 'error',
          botId,
          message: failureOf(strings().app.failures.switchRoutine, error),
        }),
      )
    },
    setDutyReview(botId: string, isOn: boolean) {
      bridge
        .setDutyReview(botId, isOn)
        .catch((error) =>
          dispatch({ kind: 'error', botId, message: failureOf(strings().app.failures.switchReview, error) }),
        )
    },
    stopReply(botId: string) {
      const runId = threads[botId]?.progress?.runId
      if (!runId) return
      bridge
        .stopReply(botId, runId)
        .catch((error) =>
          dispatch({ kind: 'error', botId, message: failureOf(strings().app.failures.stopReply, error) }),
        )
    },
    deleteMessages(botId: string, seqs: number[]) {
      bridge
        .deleteMessages(botId, seqs)
        .catch((error) => dispatch({ kind: 'error', botId, message: failureOf(strings().app.failures.delete, error) }))
    },
    ignoreAsk(botId: string, seq: number, isIgnored: boolean): Promise<boolean> {
      const ref = decisionKey(botId, seq)
      const failure = isIgnored ? strings().app.failures.ignoreAsk : strings().app.failures.unignoreAsk
      const call = (ignoreCalls.current.get(ref) ?? Promise.resolve(true))
        .then(() => bridge.ignoreAsk(botId, seq, isIgnored))
        .then(
          () => {
            if (!isIgnored) {
              histories.changed({ kind: 'unignored', botId, seq })
              dispatch({ kind: 'unignored', botId, seq })
            }
            return true
          },
          (error) => {
            dispatch({ kind: 'error', botId, message: failureOf(failure, error) })
            return false
          },
        )
      ignoreCalls.current.set(ref, call)
      call.then(() => {
        if (ignoreCalls.current.get(ref) === call) ignoreCalls.current.delete(ref)
      })
      return call
    },
    /** False when the message is refused before anything is sent; the thread shows why. */
    send(
      botId: string,
      text: string,
      files: File[],
      quoteSeq: number | null,
      miniAppId: string | null,
      onFailure?: () => void,
    ): boolean {
      const refusal = refusalOf(text, files, limits, quoteSeq, decisionEntries(threads[botId] ?? EMPTY_THREAD))
      if (refusal) {
        dispatch({ kind: 'error', botId, message: refusal })
        return false
      }
      const isDuty = isDutyRequest(text, files, quoteSeq, miniAppId)
      dispatch({ kind: 'sent', botId, quoteSeq, isDutyRequest: isDuty })
      const finish = () => {
        if (isDuty) dispatch({ kind: 'duty-request-finished', botId })
      }
      const fail = (error: unknown) => {
        onFailure?.()
        dispatch({ kind: 'send-failed', botId, quoteSeq, message: ipcErrorMessage(error) })
        finish()
      }
      sendQueue.prepare({
        botId,
        files,
        quoteSeq,
        onReady(attachments, seq) {
          bridge.send(botId, text, attachments, seq, miniAppId).then(finish, fail)
        },
        onFailure: fail,
      })
      return true
    },
  }
}

// A hidden window can stop receiving frames. Still let the request finish in the background.
function afterPaint() {
  return new Promise<void>((resolve) => {
    function finish() {
      clearTimeout(fallback)
      cancelAnimationFrame(frame)
      resolve()
    }
    let frame = requestAnimationFrame(() => {
      frame = requestAnimationFrame(finish)
    })
    const fallback = setTimeout(finish, 50)
  })
}

// checked before the bytes are read: a huge file would be loaded into memory only to be refused by the harness
function refusalOf(
  text: string,
  files: File[],
  { attachmentsPerMessage, attachmentMegabytes }: Limits,
  quoteSeq: number | null,
  entries: Entry[],
) {
  if (quoteSeq !== null && entries.findLast(({ seq }) => seq === quoteSeq)?.kind === 'tool') {
    if (!pendingDecisions(entries, Date.now()).some(({ seq }) => seq === quoteSeq))
      return strings().chat.asks.closedReply
  }
  if (text.length > MESSAGE_MAX_CHARS) return strings().app.send.tooLong(MESSAGE_MAX_CHARS, text.length)
  if (files.length > attachmentsPerMessage) return strings().app.send.tooManyFiles(attachmentsPerMessage)
  const tooBig = files.find((file) => file.size > attachmentMegabytes * BYTES_PER_MB)
  return tooBig && strings().app.send.fileTooBig(tooBig.name, attachmentMegabytes)
}

const failureOf = (what: string, error: unknown) => strings().app.failure(what, ipcErrorMessage(error))
