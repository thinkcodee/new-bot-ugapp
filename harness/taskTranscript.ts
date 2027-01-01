import { strings } from '../shared/strings'
import { clip } from './textWindow'
import type { Store } from './store'
import type { Task } from './types'

export function taskInstruction(store: Store, taskId: string): string | undefined {
  const [first] = store.range(taskId, 1, 1)
  return first?.kind === 'from-bot' ? first.text : undefined
}

export function taskConclusionText(store: Store, task: Task): string | undefined {
  if (task.status !== 'done') return
  const last = store.lastEntry(task.id)
  return last?.kind === 'bot' ? last.text : undefined
}

export function resultText(taskId: string, conclusion: { seq: number; text: string }, maxChars: number) {
  const { text, seq } = conclusion
  if (text.length <= maxChars) return { text }
  const ref = `${taskId}#${seq}`
  return {
    text: `${clip(text, maxChars)}…${strings().harness.tasks.resultClipped(text.length, ref)}`,
    isClipped: true as const,
  }
}
