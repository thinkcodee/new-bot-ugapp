import type {
  Activity,
  Entry,
  HarnessEvent,
  HistoryPage,
  PanelData,
  Preview,
  TasksAndRoutines,
  TaskView,
} from '../shared/bridge'
import { isUnfinished } from '../shared/bridge'
import type { Trace } from '../shared/debug'
import { dutyOf } from '../shared/duty'
import { MAIN_BOT_ID } from '../shared/bot'
import { checkDutyVersion } from '../shared/decisions'
import type { TaskProcess } from '../shared/taskProcess'
import { earlierInSession } from './task/earlierInSession'

import { historyPreview } from './chatHistories'
import { type TrustTally, trustTally } from '../shared/trust'
import { type TaskReply, taskReplyAfter } from './taskReply'

const MAX_TASK_TRACES = 5 // the chat's own run is always kept

/** What the renderer knows about each bot, keyed by bot id. */
export type Threads = Record<string, Thread>

export interface Thread {
  entries: Entry[]
  historyError?: string
  hasHistory: boolean // the latest page is ready
  beforeSeq?: number // exclusive cursor for older pages
  earlierDecisions?: Entry[]
  lastFallback?: NonNullable<HistoryPage['prior']>['lastFallback']
  historyStats?: { tally: TrustTally; joinedAt: number }
  beforePreview?: TaskReply
  deletionCount?: number
  isStreaming: boolean // a reply is being streamed right now; its text is in StreamedReplies, so a token renders only its bubble
  queued: string[] // sent while a turn runs; the next turn reads them
  dutyRequest?: 'pending' | { error: string }
  taskNotice?: string
  answering: number[] // quoted seqs sent from this device but not yet recorded in the chat
  error?: string
  progress?: Progress // set while a turn is running
  preview?: string // the last reply, for the sidebar; undefined until read
  lastAt?: number | null // when its chat last had an entry; null: never; undefined: not read yet
  decisions?: number // asks in its chat waiting on the user, as the harness counts them; undefined until it said
  panel: PanelData
  traces: Trace[] // its last chat turn and its latest tasks, newest first, for debug mode
  miniAppData: Record<string, MiniAppData> // by mini app id: the latest data a task put in, for its open window
  processes: Record<string, TaskProcess>
  taskSession?: TaskSession
}

interface TaskSession {
  taskId: string | null
  tasks: TaskView[]
}

/** New data a task put in a mini app, stamped with when: a window posts each one to its page once. */
export interface MiniAppData {
  data: unknown
  dataAt: number
}

interface Progress {
  runId: string // the turn, which a stop names
  activity: Activity | null
  since: number // for "· N 分钟"
  draw: number // 0..1, picks this turn's phrase so the label does not flicker
}

export type ThreadEvent =
  | { kind: 'recovered-task'; botId: string; entries: Entry[] }
  // the rest change the sidebar, the settings, the update or the open bot, not a thread; useHarness, useSettings or useUpdate takes them
  | Exclude<
      HarnessEvent,
      {
        kind:
          | 'collaborations'
          | 'context'
          | 'busy'
          | 'bot-created'
          | 'bot-renamed'
          | 'bot-moved'
          | 'bot-dismissed'
          | 'open-settings'
          | 'open-bot'
          | 'okr-mode'
          | 'update-progress'
          | 'update-error'
          | 'backup'
      }
    >
  // stamped by the listener, so the reducer needs neither the clock nor a random number
  | { kind: 'busy'; botId: string; busy: boolean; runId: string; since: number; draw: number }
  | { kind: 'trim-history'; botId: string; keepPreview: boolean }
  | { kind: 'history-failed'; botId: string; message: string }
  | { kind: 'loaded'; botId: string; entries: Entry[]; prior?: HistoryPage['prior'] }
  | { kind: 'panel'; botId: string; panel: Partial<PanelData> }
  | { kind: 'previews'; previews: Record<string, Preview> }
  | { kind: 'tasks-and-routines'; byBot: Record<string, TasksAndRoutines> }
  | { kind: 'view-task'; botId: string; taskId: string | null }
  | { kind: 'task-read'; botId: string; task: TaskView; process: TaskProcess | null }
  | { kind: 'decision-counts'; counts: Record<string, number> }
  | { kind: 'sent'; botId: string; quoteSeq: number | null; isDutyRequest?: boolean }
  | { kind: 'duty-request-finished'; botId: string }
  | { kind: 'send-failed'; botId: string; quoteSeq: number | null; message: string }

export const EMPTY_THREAD: Thread = {
  entries: [],
  hasHistory: false,
  isStreaming: false,
  queued: [],
  answering: [],
  panel: {
    duty: dutyOf(''),
    routines: [],
    flows: [],
    skills: [],
    miniApps: [],
    library: [],
    tasks: [],
    models: { main: null, chat: null, tasks: null },
  },
  traces: [],
  miniAppData: {},
  processes: {},
}

export function harnessState(state: Threads, event: ThreadEvent): Threads {
  switch (event.kind) {
    case 'recovered-task': {
      const thread = threadOf(state, event.botId)
      const entries = merge(thread.entries, event.entries)
      return patch(state, event.botId, { entries, lastAt: entries.at(-1)?.at })
    }
    case 'entry': {
      const thread = threadOf(state, event.botId)
      const last = thread.entries.at(-1)
      const entry = checkDutyVersion(event.entry, (id) => state[id]?.panel.duty.version)
      const entries = !last || last.seq < entry.seq ? thread.entries.concat(entry) : merge(thread.entries, [entry])
      const lastAt = event.entry.at
      if (event.entry.kind === 'user' && event.entry.quote) {
        const { seq } = event.entry.quote
        return patch(state, event.botId, {
          entries,
          lastAt,
          answering: thread.answering.filter((each) => each !== seq),
        })
      }
      if (event.entry.kind !== 'bot') return patch(state, event.botId, { entries, lastAt })
      // the committed reply replaces the streamed draft in the same render, so the bubble does not blink
      return patch(state, event.botId, { entries, lastAt, isStreaming: false, preview: event.entry.text })
    }
    case 'streaming':
      return patch(state, event.botId, { isStreaming: event.text !== '' })
    case 'queued':
      return patch(state, event.botId, { queued: event.texts, taskNotice: event.taskNotice })
    case 'busy': {
      if (!event.busy) return patch(state, event.botId, { progress: undefined })
      return patch(state, event.botId, {
        progress: { runId: event.runId, activity: null, since: event.since, draw: event.draw },
        error: undefined,
      })
    }
    case 'activity': {
      const { progress } = threadOf(state, event.botId)
      return progress ? patch(state, event.botId, { progress: { ...progress, activity: event.activity } }) : state
    }
    case 'error':
      return patch(state, event.botId, { error: event.message, ...(event.code === 'no-key' && { answering: [] }) })
    case 'duty-request-finished': {
      const { error } = threadOf(state, event.botId)
      return patch(state, event.botId, { dutyRequest: error ? { error } : undefined })
    }
    case 'sent': {
      const { answering, dutyRequest } = threadOf(state, event.botId)
      return patch(state, event.botId, {
        error: undefined,
        dutyRequest: event.isDutyRequest || dutyRequest === 'pending' ? 'pending' : undefined,
        answering: event.quoteSeq === null ? answering : [...answering, event.quoteSeq],
      })
    }
    case 'send-failed':
      return patch(state, event.botId, {
        error: event.message,
        answering: threadOf(state, event.botId).answering.filter((seq) => seq !== event.quoteSeq),
      })
    case 'routine-reviews': {
      const reviews = new Map(event.reviews.map((review) => [review.replySeq, review]))
      const entries = threadOf(state, event.botId).entries.map((entry): Entry => {
        const review = reviews.get(entry.seq)
        if (!review || entry.kind !== 'bot' || entry.routineReport?.taskId !== review.taskId) return entry
        return { ...entry, routineReport: { ...entry.routineReport, kind: review.isUnchanged ? 'unchanged' : 'kept' } }
      })
      return patch(state, event.botId, { entries })
    }
    case 'deleted': {
      const deleted = new Set(event.seqs)
      const thread = threadOf(state, event.botId)
      return patch(state, event.botId, {
        entries: thread.entries.filter((entry) => !deleted.has(entry.seq)),
        answering: thread.answering.filter((seq) => !deleted.has(seq)),
        deletionCount: (thread.deletionCount ?? 0) + 1,
        preview: event.preview.reply,
        lastAt: event.preview.lastAt,
        decisions: event.count,
      })
    }
    case 'unignored': {
      const entries = threadOf(state, event.botId).entries.filter(
        (entry) => entry.kind !== 'ask-ignored' || entry.ask !== event.seq,
      )
      return patch(state, event.botId, { entries })
    }
    case 'trim-history': {
      const thread = threadOf(state, event.botId)
      const entries = event.keepPreview ? historyPreview(thread.entries) : []
      if (!thread.hasHistory && entries === thread.entries) return state
      const removed = thread.entries.length - entries.length
      const historyStats =
        event.keepPreview && removed > 0 && (thread.hasHistory || thread.historyStats)
          ? {
              tally: trustTally(thread.entries, removed, thread.historyStats?.tally),
              joinedAt: thread.historyStats?.joinedAt ?? thread.entries[0].at,
            }
          : thread.historyStats
      return patch(state, event.botId, {
        entries,
        hasHistory: false,
        beforeSeq: undefined,
        earlierDecisions: undefined,
        lastFallback: undefined,
        historyStats: event.keepPreview ? historyStats : undefined,
        beforePreview: taskReplyAfter(thread.entries, thread.beforePreview, removed),
      })
    }
    case 'history-failed':
      return patch(state, event.botId, { historyError: event.message })
    case 'loaded': {
      // events may have arrived while the history was loading: keep both
      const { entries } = threadOf(state, event.botId)
      const { prior } = event
      const check = (entry: Entry) => checkDutyVersion(entry, (id) => state[id]?.panel.duty.version)
      return patch(state, event.botId, {
        hasHistory: true,
        historyError: undefined,
        beforeSeq: prior?.beforeSeq,
        earlierDecisions: prior?.decisions.map(check),
        lastFallback: prior?.lastFallback,
        historyStats: prior && {
          joinedAt: prior.joinedAt,
          tally: { ...prior.tally, completed: new Set(prior.tally.completed) },
        },
        beforePreview: undefined,
        entries: (entries.length ? merge(event.entries, entries) : event.entries).map(check),
      })
    }
    case 'panel': {
      const thread = threadOf(state, event.botId)
      return patch(state, event.botId, withPanel(thread, underEvents(thread.panel, event.panel)))
    }
    case 'routines':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, routines: event.routines } })
    case 'flows':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, flows: event.flows } })
    case 'duty': {
      const { botId, duty } = event
      const { panel } = threadOf(state, botId)
      const updated = patch(state, botId, { panel: { ...panel, duty } })
      if (duty.version === panel.duty.version) return updated
      const versionOf = (id: string) => updated[id]?.panel.duty.version
      return [...new Set([botId, MAIN_BOT_ID])].reduce((next, chat) => {
        const thread = next[chat]
        if (!thread) return next
        const check = (entry: Entry) => checkDutyVersion(entry, versionOf)
        return patch(next, chat, {
          entries: thread.entries.map(check),
          earlierDecisions: thread.earlierDecisions?.map(check),
        })
      }, updated)
    }
    case 'skills':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, skills: event.skills } })
    case 'mini-apps':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, miniApps: event.miniApps } })
    case 'mini-app-data': {
      const { miniAppData } = threadOf(state, event.botId)
      const latest = { data: event.data, dataAt: event.dataAt }
      return patch(state, event.botId, { miniAppData: { ...miniAppData, [event.miniAppId]: latest } })
    }
    case 'library':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, library: event.library } })
    case 'tasks': {
      const thread = threadOf(state, event.botId)
      const panel = { ...thread.panel, tasks: event.tasks }
      return patch(state, event.botId, withPanel(thread, panel))
    }
    case 'view-task': {
      const thread = threadOf(state, event.botId)
      return patch(state, event.botId, taskDetails(thread, thread.panel.tasks, event.taskId))
    }
    case 'task-read': {
      const thread = threadOf(state, event.botId)
      const session = thread.taskSession
      if (!session?.taskId || !inSession(session, event.task.id)) return state
      const { task, process } = event
      const known = session.tasks.find((item) => item.id === task.id)
      const taskSession =
        !known || isUnfinished(known)
          ? sessionOf(session.taskId, thread.panel.tasks, [task, ...session.tasks])
          : session
      const processes = process ? { ...thread.processes, [task.id]: process } : thread.processes
      return patch(state, event.botId, { taskSession, processes })
    }
    case 'task-process': {
      const thread = threadOf(state, event.botId)
      const { taskId } = event.process
      const task =
        thread.panel.tasks.find(({ id }) => id === taskId) ?? thread.taskSession?.tasks.find(({ id }) => id === taskId)
      const viewing = inSession(thread.taskSession, taskId)
      if (task && !isUnfinished(task) && !viewing) return state
      // A recorder flush sends the process just before the task list. Keep one such update across startup.
      const processes =
        task || viewing ? thread.processes : keptProcesses(thread.processes, thread.panel.tasks, thread.taskSession)
      return patch(state, event.botId, { processes: { ...processes, [taskId]: event.process } })
    }
    case 'decisions':
      return patch(state, event.botId, { decisions: event.count })
    case 'models':
      return patch(state, event.botId, { panel: { ...threadOf(state, event.botId).panel, models: event.models } })
    case 'trace':
      return patch(state, event.botId, {
        traces: withTrace(threadOf(state, event.botId).traces, event.trace, event.botId),
      })
    case 'previews':
      return withSnapshots(state, event.previews, (thread, { reply, lastAt }) => ({
        preview: thread.preview ?? reply,
        lastAt: thread.lastAt === undefined ? lastAt : thread.lastAt,
      }))
    case 'decision-counts':
      return withSnapshots(state, event.counts, (thread, count) => ({ decisions: thread.decisions ?? count }))
    case 'tasks-and-routines':
      return withSnapshots(state, event.byBot, (thread, snapshot) =>
        withPanel(thread, underEvents(thread.panel, snapshot)),
      )
    default:
      return event satisfies never
  }
}

function withPanel(thread: Thread, panel: PanelData) {
  if (!thread.taskSession?.taskId && thread.processes === EMPTY_THREAD.processes) return { panel }
  return { panel, ...taskDetails(thread, panel.tasks, thread.taskSession?.taskId ?? null) }
}

function taskDetails(thread: Thread, tasks: TaskView[], taskId: string | null) {
  let taskSession = thread.taskSession
  if (taskId) {
    const known = taskSession?.tasks
    taskSession = sessionOf(taskId, tasks, known?.some((task) => task.id === taskId) ? known : [])
  } else if (taskSession?.taskId) {
    taskSession = { taskId: null, tasks: taskSession.tasks }
  }
  return { taskSession, processes: keptProcesses(thread.processes, tasks, taskSession) }
}

function sessionOf(taskId: string, tasks: TaskView[], known: TaskView[]): TaskSession {
  const past = (id: string) => known.find((task) => task.id === id)
  const task = tasks.find((item) => item.id === taskId) ?? past(taskId)
  return { taskId, tasks: task ? [task, ...earlierInSession(tasks, task, past)] : [] }
}

const inSession = (session: TaskSession | undefined, taskId: string) =>
  session?.taskId && (session.taskId === taskId || session.tasks.some(({ id }) => id === taskId))

function keptProcesses(processes: Thread['processes'], tasks: TaskView[], session: TaskSession | undefined) {
  const keep: Thread['processes'] = {}
  for (const process of Object.values(processes)) {
    if (inSession(session, process.taskId) || tasks.some((task) => task.id === process.taskId && isUnfinished(task)))
      keep[process.taskId] = process
  }
  return Object.keys(keep).length ? keep : EMPTY_THREAD.processes
}

function withSnapshots<Snapshot>(
  state: Threads,
  byBot: Record<string, Snapshot>,
  changes: (thread: Thread, snapshot: Snapshot) => Partial<Thread>,
): Threads {
  const next = { ...state }
  for (const [botId, snapshot] of Object.entries(byBot)) {
    const thread = threadOf(state, botId)
    next[botId] = { ...thread, ...changes(thread, snapshot) }
  }
  return next
}

const threadOf = (state: Threads, botId: string) => state[botId] ?? EMPTY_THREAD

/** A snapshot read from the harness, under what events or an earlier snapshot already brought, which is newer. */
function underEvents(panel: PanelData, snapshot: Partial<PanelData>): PanelData {
  const newer = <K extends keyof PanelData>(key: K): PanelData[K] =>
    panel[key] === EMPTY_THREAD.panel[key] ? (snapshot[key] ?? panel[key]) : panel[key]
  return {
    duty: newer('duty'),
    routines: newer('routines'),
    flows: newer('flows'),
    skills: newer('skills'),
    miniApps: newer('miniApps'),
    library: newer('library'),
    tasks: newer('tasks'),
    models: newer('models'),
  }
}

function patch(state: Threads, botId: string, changes: Partial<Thread>): Threads {
  return { ...state, [botId]: { ...threadOf(state, botId), ...changes } }
}

// a run reports itself again at every step: the newer report replaces the older one in place
function withTrace(traces: Trace[], trace: Trace, botId: string): Trace[] {
  const next = [trace, ...traces.filter((known) => known.id !== trace.id)].sort((a, b) => b.startedAt - a.startedAt)
  const tasks = next.filter((known) => known.id !== botId).slice(0, MAX_TASK_TRACES)
  return next.filter((known) => known.id === botId || tasks.includes(known))
}

function merge(known: Entry[], incoming: Entry[]): Entry[] {
  const seen = new Set(known.map((entry) => entry.seq))
  return [...known, ...incoming.filter((entry) => !seen.has(entry.seq))].sort((a, b) => a.seq - b.seq)
}
