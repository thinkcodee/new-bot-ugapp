import type { Entry, HarnessEvent } from '../shared/bridge'
import { askOf, type Decision, isTaskOfferFresh, type TaskOffer } from '../shared/decisions'
import { newId } from '../shared/newId'
import { strings } from '../shared/strings'
import { taskCardOf, withTaskCard } from '../shared/taskCard'
import { checkFlow } from './flows'
import { isTaskRequest } from './isTaskRequest'
import { hasActiveTaskAction, sameGitHubAction } from './sameTaskAction'
import { taskTargets } from './taskEvidence'
import type { Store } from './store'
import type { TaskRunner } from './tasks'
import type { Task } from './types'

type Action = Omit<TaskOffer, 'sourceSeq' | 'offer' | 'flowUpdatedAt' | 'preflightId'>

export function taskOffer(store: Store, botId: string, inputs: Entry[], action: Action): TaskOffer {
  checkTaskTarget(store, botId, action.botId, action.flowId)
  const [source] = inputs
  if (inputs.length !== 1 || !isTrusted(store, botId, source) || store.wasDeleted(botId, source.seq))
    throw new Error('需要单条有效的用户请求或本聊天的任务结果才能请求执行授权。请先澄清。')
  const flow = store.get().bots[botId].flows.find((item) => item.id === action.flowId)
  const preflight = source.kind === 'task-result' ? store.task(source.taskId) : store.pendingPreflight(botId)
  const isFollowUp =
    preflight?.isFollowUpApprovalRequired &&
    (source.kind === 'task-result' || (source.kind === 'user' && !isIndependentRequest([source], botId, action)))
  return {
    ...action,
    evidence: taskTargets(action.brief, action.evidence, source.kind === 'user' ? source.text : undefined),
    sourceSeq: source.seq,
    ...(isFollowUp && { preflightId: preflight.id }),
    offer: newId('offer'),
    flowUpdatedAt: flow?.updatedAt,
  }
}

export function checkTaskTarget(store: Store, botId: string, runAs: string, flowId?: string) {
  if (!store.get().roster.includes(runAs)) throw new Error(`没有 id 为 ${runAs} 的 Bot`)
  if (flowId && runAs !== botId) throw new Error(`只有你自己能按你的流程做。填了 flowId 时，botId 必须是「${botId}」。`)
  if (flowId) checkFlow(store, botId, flowId)
}

function isTrusted(store: Store, botId: string, source?: Entry) {
  if (source?.kind === 'user') return !source.appliedToTask && !source.isMobileChat && !source.miniApp?.isSentByApp
  if (source?.kind !== 'task-result') return false
  const task = store.task(source.taskId)
  return task?.requestedBy === botId && !task.mobileGrant && task.status === source.status
}

export function taskApproval(
  initial: Decision[],
  inputs: Entry[],
  botId: string,
  action: Action & { miniAppId?: string },
  hasProtectedResult: boolean,
) {
  const users = inputs.filter((entry) => entry.kind === 'user')
  if (users.length && users.every(isBareConfirmation)) return 'before'
  const steps = users.map((source) => approvalStep(source.text, action))
  if (steps.includes('before')) return 'before'
  const offers = initial.flatMap(({ ask }) => (ask.kind === 'question' && ask.question.task ? [ask.question.task] : []))
  if (offers.some(({ title, brief }) => title === action.title || brief === action.brief)) return 'before'
  if ((hasProtectedResult || offers.length) && !isIndependentRequest(users, botId, action)) return 'before'
  return users[steps.indexOf('after')]?.seq
}

function isIndependentRequest(
  users: Extract<Entry, { kind: 'user' }>[],
  botId: string,
  action: Action & { miniAppId?: string },
) {
  const [source] = users
  if (users.length !== 1 || source.miniApp || source.quote || source.isMobileChat || source.appliedToTask) return false
  if (action.evidence?.github || action.miniAppId) return false
  if (action.botId !== botId || action.flowId || action.brief !== source.text.trim() || !isTaskRequest(action.brief))
    return false
  if (
    !/^(?:(?:请)?(?:帮我)?(?:查一下|创建|整理|生成|写|查找|下载|列出|汇总|分析|核对)\s*\S{2}|(?:please )?(?:check|write|create) .{3})/iu.test(
      action.brief,
    )
  )
    return false
  return !/同意|批准|继续|之前|刚才|上面|这个|那个|照做|执行|\b(?:approve|continue|that|this|it|proceed)\b/iu.test(
    action.brief,
  )
}

const ASK_FIRST =
  /(?:先|再|请|前|必须|需要)询?问我|(?:等|待|让|请|需要?|经|征得|征求|得到|取得|向|和|跟|找)我(?:的)?(?:确认|授权|同意|批准|审批)|前(?:请|必须|需要)?(?:先|再)?确认(?:$|后)|(?:确认|同意|批准|授权|审批)(?:之?前不要|之?后[再才]|了再|才能)|(?:先|再)(?:确认|审批)(?:$|再)/u
const ASK_FIRST_EN =
  /\b(?:ask me (?:first|before)|ask before|(?:wait|ask) for (?:my )?(?:approval|permission|confirmation)|(?:get|need|require) my (?:approval|permission|confirmation)|wait for me to (?:approve|confirm)|(?:until|after) I (?:confirm|approve))\b/iu
const WAIVED =
  /(?:不用|无需|不必|不需要|别|不要)(?:先|再)?(?:问我|确认|征得|征求|等我|让我)|\b(?:no need to|do not|don't) ask\b/iu
const CHECK = /预检|只读|检查|查看|核对|查询|\b(?:check|preflight|inspect|review|verify)\b/iu
const CHANGE =
  /(?<!不要|禁止|勿|不得|不|能否)(?:合并|推送|部署|发布|发版|触发|写入|删除|修改|提交)(?!条件|状态|权限|前|结果)|(?<!do not |don't )\b(?:merge|push|deploy|trigger|publish|write|delete|commit)\b/iu

function approvalStep(text: string, action: Action) {
  const parts = text.split(/[，。；,;.!！\n]+/u)
  const gate = parts.findIndex((part) => (ASK_FIRST.test(part.trim()) || ASK_FIRST_EN.test(part)) && !WAIVED.test(part))
  if (gate < 0) return
  if (!gate || action.flowId || !parts.slice(0, gate).some((part) => CHECK.test(part))) return 'before'
  return CHECK.test(action.brief) && !CHANGE.test(action.brief) ? 'after' : 'before'
}

const CONSENT_ONLY =
  /^(?:我?(?:同意|确认|批准|授权|允许|接受)(?:并?执行)?|没问题|是的?|好的?|可以|行|请?(?:现在|马上|立即|直接)?(?:执行|开始执行|运行|照办|照做|开工)|开始吧|继续吧|yes|ok(?:ay)?|approved?(?: and run)?|confirm|go ahead|(?:please )?(?:proceed|run|do it|execute))$/iu

export function isBareConfirmation(source: Extract<Entry, { kind: 'user' }>) {
  if (source.miniApp || source.attachments?.length || source.text.length > 80) return false
  const phrases = source.text
    .trim()
    .split(/[，。,.!！]+/u)
    .filter(Boolean)
  return (
    phrases.length > 0 &&
    phrases.every(
      (phrase) => CONSENT_ONLY.test(phrase.trim()) || Boolean(source.quote && /^(?:开始|继续)$/u.test(phrase.trim())),
    )
  )
}

export function createTaskOffers(
  store: Store,
  tasks: TaskRunner,
  emit: (event: HarnessEvent) => void,
  isChanging: (botId: string) => boolean,
) {
  function answer(botId: string, seq: number, offer: string, isAccepted: boolean) {
    const previous = store.taskDecision(botId, seq)
    if (previous) {
      const saved = previous.taskDecision
      if (saved?.offer !== offer || saved.isAccepted !== isAccepted || saved.isExpired)
        throw new Error(strings().harness.tasks.approvalStale)
      const entries = store.range(botId, previous.seq, previous.seq + (isAccepted ? 1 : 0))
      return entries.flatMap((entry) => {
        if (entry.seq === previous.seq) return [entry]
        const card = taskCardOf(entry)
        const visible = withTaskCard(entry)
        return visible && card?.name === 'start_task' && card.output.taskId === saved.taskId ? [visible] : []
      })
    }
    const pending = store.decisions(botId).find((item) => item.seq === seq)
    const action = pending?.ask.kind === 'question' && pending.ask.question.task
    if (!action || action.offer !== offer) throw new Error(strings().harness.tasks.approvalStale)
    if (isAccepted && (isChanging(botId) || !isValid(store, botId, pending, action)))
      throw new Error(strings().harness.tasks.approvalStale)
    if (isAccepted && hasActiveTaskAction(store, botId, action)) {
      settle(botId, seq, action, 'duplicate')
      throw new Error(strings().harness.chat.taskAlreadyActive)
    }
    const target = action.evidence?.github
    if (
      isAccepted &&
      target &&
      store.githubTaskResults(target.repository, pending.at).some((item) => sameGitHubAction(item, target))
    ) {
      settle(botId, seq, action, 'duplicate')
      throw new Error(strings().harness.chat.taskAlreadyAttempted)
    }
    settle(botId, seq, action, isAccepted ? 'accepted' : 'declined')
  }

  function expire(botId: string, pending: Decision[], stopped?: Entry[]) {
    return pending.filter((item) => {
      const { seq, ask } = item
      const action = ask.kind === 'question' && ask.question.task
      if (!action) return true
      if (!stopped?.some((entry) => entry.seq === action.sourceSeq) && isValid(store, botId, item, action)) return true
      settle(botId, seq, action, 'expired')
      return false
    })
  }

  function settle(
    botId: string,
    seq: number,
    action: TaskOffer,
    state: 'accepted' | 'declined' | 'expired' | 'duplicate',
  ) {
    const isAccepted = state === 'accepted'
    const isExpired = state === 'expired' || state === 'duplicate'
    const { offer, title, brief, flowId, evidence } = action
    const input = { botId: action.botId, title, brief, flowId, evidence }
    const saved: Entry[] = []
    function record(task?: Task) {
      if (store.taskDecision(botId, seq)) throw new Error(strings().harness.tasks.approvalStale)
      const taskDecision = {
        offer,
        isAccepted,
        taskId: task?.id,
        ...(isExpired && { isExpired: true as const }),
        ...(state === 'duplicate' && { isDuplicate: true as const }),
      }
      saved.push(store.append(botId, { kind: 'ask-ignored', ask: seq, isAutomatic: true, taskDecision }))
      if (!isExpired && action.preflightId) {
        const preflight = store.task(action.preflightId)
        if (preflight?.requestedBy === botId && preflight.isFollowUpApprovalRequired && preflight.endedAt !== undefined)
          store.saveTask({ ...preflight, isFollowUpApprovalRequired: undefined })
      }
      if (task) {
        const output = { taskId: task.id, status: task.status }
        saved.push(store.append(botId, { kind: 'tool', name: 'start_task', input, output }))
      }
    }
    if (isAccepted)
      tasks.start({ ...input, requestedBy: botId, source: { kind: 'chat' } }, { kind: 'approval', seq, record })
    else store.transaction(record)
    for (const item of saved) {
      const entry = withTaskCard(item)
      if (entry) emit({ kind: 'entry', botId, entry })
    }
  }

  return { answer, expire }
}

function isValid(store: Store, botId: string, { seq, at }: Decision, action: TaskOffer) {
  if (!isTaskOfferFresh(at, Date.now())) return false
  return !store.hasNewerUser(botId, action.sourceSeq) && isUnchanged(store, botId, seq, action)
}

export function checkApprovedTask(store: Store, task: Task, seq: number, brief: string) {
  const [entry] = store.range(task.requestedBy, seq, seq)
  const ask = entry && askOf(entry)
  const action = ask?.kind === 'question' && ask.question.task
  const decision = store.taskDecision(task.requestedBy, seq)?.taskDecision
  if (
    !action ||
    !decision?.isAccepted ||
    decision.taskId !== task.id ||
    decision.offer !== action.offer ||
    action.botId !== task.botId ||
    action.flowId !== task.flowId ||
    action.brief !== brief ||
    !isUnchanged(store, task.requestedBy, seq, action)
  )
    throw new Error(strings().harness.tasks.approvalStale)
}

function isUnchanged(store: Store, botId: string, seq: number, action: TaskOffer) {
  const { roster, bots } = store.get()
  if (!roster.includes(botId) || !roster.includes(action.botId) || action.sourceSeq >= seq) return false
  const [source] = store.range(botId, action.sourceSeq, action.sourceSeq)
  if (!isTrusted(store, botId, source)) return false
  if (action.preflightId) {
    const preflight = store.task(action.preflightId)
    if (!preflight || preflight.requestedBy !== botId || preflight.endedAt === undefined) return false
    if (preflight.preflightSeq && store.wasDeleted(botId, preflight.preflightSeq)) return false
  }
  if (!action.flowId) return action.flowUpdatedAt === undefined
  const flow = bots[botId].flows.find((item) => item.id === action.flowId)
  return action.botId === botId && flow !== undefined && flow.updatedAt === action.flowUpdatedAt
}
