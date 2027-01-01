import type { AppBridge } from '../../shared/bridge'
import type { ContextView } from '../../shared/debug'
import { type ContextFill, contextTokens } from './contextTokens'

const MAX_GAUGES = 64

interface Snapshot {
  context: ContextView | null
  fill: ContextFill
}

interface Visit {
  botId: string
  snapshot?: Snapshot
  load?: () => void
}

export type DebugContext = ReturnType<typeof createDebugContext>

/** Only the open island needs the prompt. Keep the last two gauge numbers for a return visit while it reloads. */
export function createDebugContext() {
  const gauges = new Map<string, { context: null; fill: ContextFill }>()
  const listeners = new Set<() => void>()
  let active: Visit | undefined

  function update(botId: string, context: ContextView | null) {
    gauges.delete(botId)
    if (active?.botId !== botId) return
    active = { botId }
    if (context) {
      const fill = { tokens: contextTokens(context).total, windowTokens: context.windowTokens }
      active.snapshot = { context, fill }
      gauges.set(botId, { context: null, fill })
      const oldest = gauges.keys().next().value
      if (gauges.size > MAX_GAUGES && oldest !== undefined) gauges.delete(oldest)
    }
    for (const listener of listeners) listener()
  }

  return {
    watch(botId: string, read: AppBridge['context'], report: (error: unknown) => void) {
      const request: Visit = {
        botId,
        load() {
          request.load = undefined
          read(botId).then(
            (context) => {
              if (active === request) update(botId, context)
            },
            (error) => {
              if (active === request) report(error)
            },
          )
        },
      }
      active = request
      return () => {
        active = undefined
      }
    },
    load(botId: string) {
      if (active?.botId === botId) active.load?.()
    },
    update,
    clear() {
      active = undefined
      gauges.clear()
    },
    of: (botId: string) => (active?.botId === botId ? active.snapshot : undefined) ?? gauges.get(botId),
    subscribe(listener: () => void) {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
  }
}
