import type { TaskEvidence } from '../shared/taskEvidence'
import type { Store } from './store'
import { taskInstruction } from './taskTranscript'
import type { NewTask } from './types'

export type TaskAction = Pick<NewTask, 'botId' | 'flowId' | 'miniAppId' | 'evidence' | 'brief' | 'model'>

export function sameTaskAction(left: TaskAction, right: TaskAction) {
  const first = left.evidence?.github
  const next = right.evidence?.github
  if (first && next) return sameGitHubAction(first, next)
  if (left.botId !== right.botId || left.flowId !== right.flowId || left.miniAppId !== right.miniAppId) return false
  if (
    !left.evidence &&
    !right.evidence &&
    left.model &&
    right.model &&
    (left.model.model !== right.model.model || left.model.accountId !== right.model.accountId) &&
    /^(?:分析|总结|解释|翻译|analyse\b|analyze\b|summarize\b|translate\b)/iu.test(left.brief)
  )
    return false
  const targets = right.evidence?.files
  if (left.evidence?.files && targets && !left.evidence.files.some((file) => targets.includes(file))) return false
  return instruction(left.brief) === instruction(right.brief)
}

export function hasActiveTaskAction(store: Store, requestedBy: string, action: TaskAction) {
  const target = action.evidence?.github
  return store.unfinishedTasks().some((task) => {
    if (task.evidence?.github && target) return sameGitHubAction(task.evidence.github, target)
    if (!task.approvalSeq || task.requestedBy !== requestedBy || task.botId !== action.botId) return false
    const brief = taskInstruction(store, task.id)
    return brief && sameTaskAction(action, { ...task, brief })
  })
}

type GitHub = NonNullable<TaskEvidence['github']>

export function sameGitHubAction(first: GitHub, next: GitHub) {
  if (first.repository.toLowerCase() !== next.repository.toLowerCase()) return false
  if (first.pullNumber && first.pullNumber === next.pullNumber) return true
  if (first.tag && first.tag === next.tag) return true
  if (!first.workflow || first.workflow !== next.workflow || first.branch !== next.branch) return false
  if (first.pullNumber && next.pullNumber) return false
  if (first.tag && next.tag) return false
  if (!first.headSha || !next.headSha) return true
  const left = first.headSha.toLowerCase()
  const right = next.headSha.toLowerCase()
  return left.startsWith(right) || right.startsWith(left)
}

function instruction(brief: string) {
  return /^(?:请)?合并\s*(?:PR\s*)?#\d+。$/iu.test(brief) ? brief.slice(0, -1) : brief
}
