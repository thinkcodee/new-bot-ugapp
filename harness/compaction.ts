import { generateText } from 'ai'
import type { Entry } from '../shared/bridge'
import type { Compaction } from '../shared/debug'
import { currentLanguage, type Language } from '../shared/language'
import type { Limits } from '../shared/limits'
import { strings } from '../shared/strings'
import { modelIdOf, type ModelObject } from './runModel'
import { sessionHeaders } from './sessionHeaders'
import type { Store } from './store'
import { entryText, speaker } from './transcriptText'
import { usageOf } from './usage'

// the model reads it whatever the app's language; the summary comes in the app's language
const SUMMARY_INSTRUCTIONS: Record<Language, string> = {
  zh: '把对话压缩成中文要点摘要：保留决定、约定、待办、事实和数字，去掉寒暄。只输出摘要。',
  en: '把对话压缩成英文要点摘要：保留决定、约定、待办、事实和数字，去掉寒暄。只输出摘要。',
}

export function createCompaction(store: Store, limits: () => Limits) {
  const lineOf = (entry: Entry, botName: string) => `${speaker(entry, store.get(), botName)}：${entryText(entry)}`

  async function compact(
    botId: string,
    model: ModelObject,
    runId: string,
    abortSignal: AbortSignal,
  ): Promise<Compaction> {
    const bot = store.get().bots[botId]
    const { keepRecent, compactAbove } = recentWindow()
    const pending = store.seqsAfter(botId, bot.summarizedUpTo)
    const skipped = { pending: pending.length, threshold: compactAbove, folded: 0 }
    if (pending.length <= compactAbove) return skipped
    const folded = pending.length - keepRecent
    let summary = bot.summary
    for (let start = 0; start < folded; start += compactAbove) {
      const through = pending[Math.min(start + compactAbove, folded) - 1]
      const deletions = store.deletedThrough(botId, through)
      const lines = store.range(botId, pending[start], through).map((entry) => lineOf(entry, bot.name))
      if (!lines.length) continue
      const { text, usage, finishReason, rawFinishReason } = await generateText({
        model,
        system: SUMMARY_INSTRUCTIONS[currentLanguage()],
        prompt: [summary && `已有摘要：\n${summary}`, `新增对话：\n${lines.join('\n')}`].filter(Boolean).join('\n\n'),
        headers: sessionHeaders(botId),
        abortSignal,
        timeout: limits().modelSilenceSeconds * 1000,
      })
      abortSignal.throwIfAborted()
      const counted = usageOf(usage)
      if (counted)
        store.addUsage({ at: Date.now(), runId, transcriptId: botId, botId, model: modelIdOf(model), ...counted })
      if (store.deletedThrough(botId, through) !== deletions) return compact(botId, model, runId, abortSignal)
      const complete = finishReason === 'stop' || (finishReason === 'other' && !rawFinishReason)
      if (!text.trim() || !complete) throw new Error(strings().harness.chat.summaryFailed)
      summary = text.trim()
      store.updateBot(botId, { summary, summarizedUpTo: through, summarizedDeletions: deletions })
    }
    return { ...skipped, folded }
  }

  /** How many entries a chat sends verbatim; past twice as many, the older ones are folded into the bot's summary. */
  function recentWindow() {
    const keepRecent = limits().recentEntries
    return { keepRecent, compactAbove: keepRecent * 2 }
  }

  return { compact, recentWindow, lineOf }
}
