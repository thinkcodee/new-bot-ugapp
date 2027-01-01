import { expect, it } from 'vitest'
import type { Entry } from '../shared/bridge'
import { strings } from '../shared/strings'
import { taskReceipts } from './taskReceipts'
import type { Task } from './types'

const chat = () => strings().harness.chat
const receipts = (lookup: (id: string) => Task | undefined = () => undefined, inputs: Entry[] = []) =>
  taskReceipts('chief', { task: lookup, taskDecision: () => undefined, unfinishedTasks: () => [] }, inputs)
const stamp = { seq: 1, at: 1, kind: 'tool' } as const
const user = (text: string) => ({ ...stamp, kind: 'user' as const, text })
const previousId = 'tmyb9xxqrzp4xx'
const start = { ...stamp, name: 'start_task', input: { title: '发版', brief: '发版', botId: 'chief' } }
const report = {
  kind: 'task-result',
  at: 1,
  seq: 1,
  title: '发版',
  taskId: 't1',
  text: '已交回',
  status: 'failed',
} as const
const task = (id: string, status: Task['status'] = 'running'): Task => ({
  id,
  title: '发版',
  requestedBy: 'chief',
  botId: 'chief',
  source: { kind: 'chat' },
  status,
  statusText: '',
  createdAt: 1,
})

it.each([
  '如何创建任务？创建任务的方法如下。',
  '先别开任务。我不会开任务。',
  '可以帮你开任务，等你确认。',
  '可以，等你确认后我就开任务。',
  '如果可以，我马上开始执行。',
  '可以，任务开始了以后你就会看到卡片。',
  '开了任务以后，你会看到一张卡片。',
  '任务栏已经在左边了。',
  '任务队列已经在计算可用资源。',
  '例行任务已建好。',
  '三条例行任务建在我名下并已启用。',
  '定时任务已经启动。',
  '后台那个基线任务还在跑。',
  '还有三条任务在跑。',
  '现在有三条任务正在执行。',
  '这条任务仍在排队中。',
  '完成后回我一句已放入资料库，我立刻开任务重跑。',
  '确认后，我就开任务。',
  '等构建通过，我再开任务。',
  'The recurring task is running.',
  'The existing task is running.',
  'Once you confirm, I will start a task.',
  '程序开始执行后就能看到日志。',
  '我去做饭的路上看到了小鸟。',
  '我去跑步了。',
  '你让我去查的问题是什么？',
  '你说过我去查一下，这句是什么意思？',
  '等待你确认后，我就去做。',
  '你点同意，我马上开始执行。',
  '正在运行的日报任务已发出停止请求。',
  '你要清就说一声，我开任务一次清掉。',
  '上方还有一张卡等你回（要不要我现在开任务查）。',
  '有导出文件的话，直接告诉我路径，我开个任务去读。',
  '任务反馈检查点文件攒到三十轮明细、已在记录中注明。',
  '我还没开任务，不会开始执行。',
  '我们之前的任务号是 tmyb9xxqrzp4xx。',
  '日志里的 `Task tmyb9xxqrzp4xx has been started` 是什么意思。',
  '他当时说“任务已开。”接下来就没动静了。',
  '文档写着「开始执行。任务已开。」',
  '在 `start_task` 成功后才显示“任务已经开始”。',
  '任务已开启这个示例用于讲解界面。',
  '任务创建失败，我没有开始执行。',
  '开启一个任务的时候，先取锁。',
  '任务已开始这一状态是什么意思？',
  'Task runner started in your logs.',
  'TypeScript 的类型检查正在执行。',
  'The `Task` class has a started property.',
  '你说过“任务 `tmy79g1tgtcsv` 已开”。',
  '「任务已开」这个说法容易误解。',
  '昨天的任务已经在排队了。',
  '任务还没有启动。',
  '我已经安排好了周末计划。',
  'The last task was started yesterday.',
  'The task has not started.',
  'The task can be started with a button.',
  'For example, I started the task.',
  '> Task started.',
  '```js\nconsole.log("任务已开")\n```',
])('keeps explanations, examples and earlier work unchanged (%s)', (text) => {
  const turn = receipts()
  expect(turn.checked(text)).toBe(text)
  expect(turn.notice()).toBeUndefined()
  expect(turn.canReview()).toBe(false)
})

it.each([
  '好的，开始执行！',
  '可以，任务 `tmyb9xxqrzp4xx` 已开，执行第 5~6 步。',
  '任务 tmybeiqtacxub 已开。',
  '任务 `tmybeiqtacxub` 正在执行。',
  '任务开始了，稍后告诉你。',
  '我这就去处理。',
  '马上安排后台任务。',
  '我刚给你开了一个任务。',
  '我马上去做，完成后告诉你。',
  '已启动后台任务。任务号：`tmy79g1tgtcsv`。',
  '任务号：tmyb9xxqrzp4xx。',
  '试查任务已经开跑了（任务 id tmy79g1tgtcsv），它正在用浏览器。',
  '重试任务已经开跑了（任务 id tmy79g1tgtcsv），这次用 A 跑。',
  '任务已开（id tmy79g1tgtcsv），正在按要求处理。',
  '重算任务（`tmy79g1tgtcsv`）正在运行，按要求处理。',
  '我已开任务 `tmy79g1tgtcsv`（只读）：重新核对。',
  '已开任务 `tmy79g1tgtcsv`：交给 Codex。',
  '开出去了，任务号 `tmy79g1tgtcsv`。',
  '已开任务 `tmy79g1tgtcsv`：把 #52 修掉。',
  '已开任务 `tmy79g1tgtcsv`，同时把记录器路径改正。',
  '任务 `tmyb9xxqrzp4xx` 已开，执行第 5~6 步：',
  '我已经开始执行了，稍等。',
  '收到，已开始执行。',
  '后台任务已启动。',
  '已经派出去了。',
  '我马上去合并 PR #1697。',
  '我已在后台执行。',
  '好的，正在后台处理。',
  '我现在就去跑测试。',
  '我已启动一个后台任务。',
  '我先开个任务处理。',
  '我会马上开始执行。',
  '我已安排后台执行。',
  '已派单，稍等。',
  '我已经开始在后台跑了。',
  '我已经开始执行了，之后再汇报。',
  '我这就去查，稍后给你答复。',
  'I am running it now.',
  'I will run it in the background.',
  '任务 `tmyb9xxqrzp4xx` 已开，如果有问题再告诉我。',
  'Task ID: tmyb9xxqrzp4xx',
  'I am starting a background task now.',
  'I have started the task.',
  'It is running in the background.',
])('rejects an unsupported execution claim (%s)', (text) => {
  const turn = receipts()
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
  expect(turn.canReview()).toBe(true)
})

it('streams ordinary explanations that mention tasks', () => {
  const turn = receipts()
  const text = '后台任务如何工作呢？下文举例说明。'
  expect(turn.preview(text, text)).toBe(true)
  expect(turn.preview('TypeScript 的类型', 'TypeScript 的类型')).toBe(true)
})

it.each(['running', 'waiting', 'done', 'interrupted', 'stopped', 'failed'] as const)(
  'answers a status inquiry from the current %s task record without inferring a launch',
  (status) => {
    const turn = receipts((id) => task(id, status), [user(`任务 ${previousId} 进度如何？`)])
    const text = `任务 ${previousId} 正在执行。`
    expect(turn.preview(text, text)).toBe(false)
    expect(turn.checked(text)).toBe('')
    expect(turn.notice()).toBe(chat().taskStatus(previousId, strings().task.phase[status]))
    expect(turn.canReview()).toBe(false)
  },
)

it('uses the original task status and keeps other facts in an English status answer', () => {
  const turn = receipts((id) => ({ ...task(id), isStopRequested: true }), [user(`Status of task ${previousId}?`)])
  expect(turn.checked(`Task ${previousId} is running. The source is local.`)).toBe('The source is local.')
  expect(turn.notice()).toBe(chat().taskStatus(previousId, strings().task.phase.stopping))
})

it('does not present a missing or foreign task as active in the current chat', () => {
  for (const lookup of [() => undefined, (id: string) => ({ ...task(id), requestedBy: 'secretary' })]) {
    const turn = receipts(lookup, [user(`查看 ${previousId} 的进度`)])
    expect(turn.checked(`任务 ${previousId} 正在执行。`)).toBe('')
    expect(turn.notice()).toBe(chat().taskStatusUnknown)
    expect(turn.canReview()).toBe(false)
  }
})

it('does not allow a previous task to verify a fresh request mentioning the same task id', () => {
  const turn = receipts(task, [user(`重跑任务 ${previousId}`)])
  expect(turn.checked(`任务 ${previousId} 已开。`)).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
})

it('does not allow a quoted id to qualify as a status inquiry', () => {
  const turn = receipts(task, [{ ...user('同意'), quote: { seq: 9, text: `任务 ${previousId} 进度如何？` } }])
  expect(turn.checked(`任务 ${previousId} 已开。`)).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
})

it.each([
  user('请合并 PR #1697'),
  user('Merge PR #1697'),
  user('Please merge PR #1697'),
  user('请触发 release.yml'),
  { ...user('同意'), quote: { seq: 9, text: '现在合并 #1697 后触发发布？' } },
])('does not confirm an external operation without a receipt for "$text"', (input) => {
  const turn = receipts(undefined, [input])
  const text = 'PR #1697 已合并，发布流程已触发。'
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
})

it('does not use a chat history search as proof of a requested external change', () => {
  const turn = receipts(undefined, [user('请合并 PR #1697')])
  turn.record({ ...stamp, name: 'search_history', input: { query: 'PR #1697' }, output: [] })
  const text = 'PR #1697 已合并。'
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
  expect(turn.canReview()).toBe(false)
})

it('never proposes a new action on a bare authorization following an unverified completion claim', () => {
  const turn = receipts(undefined, [user('请执行')])
  expect(turn.checked('I merged PR #1697.')).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
  expect(turn.canReview()).toBe(false)
})

it('preserves a quoted request to summarize an earlier operation after simple assent', () => {
  const turn = receipts(undefined, [{ ...user('同意'), quote: { seq: 8, text: '要我总结上次发布的记录吗？' } }])
  const text = 'PR #1697 已合并，发布流程已触发。'
  expect(turn.checked(text)).toBe(text)
  expect(turn.notice()).toBeUndefined()
})

it.each([
  ['请总结昨天的发版记录', 'PR #1697 已合并，发布流程已触发。'],
  ['请合并这两段文字', '已合并，内容如下。'],
  ['请合并 PR #1697', '昨天 PR #1697 已合并。'],
  ['请合并 PR #1697', '此前 PR #1697 已合并。'],
  ['Please merge PR #1697', 'PR #1697 was merged last week.'],
  ['请合并 PR #1697', '“PR #1697 已合并”是示例，实际状态尚未确认。'],
  ['请合并 PR #1697', '没有证据表明 PR #1697 已合并。'],
  ['请解释发版命令', 'The release was published.'],
  ['合并 PR #1697 是什么时候？', 'PR #1697 已合并。'],
  ['同意', '分析已完成。'],
])('preserves ordinary text when asked "%s"', (request, response) => {
  const turn = receipts(undefined, [user(request)])
  expect(turn.checked(response)).toBe(response)
  expect(turn.notice()).toBeUndefined()
})

it.each([true, false])('reconciles a duplicate in either delivery order (duplicate first: %s)', (isFirst) => {
  const turn = receipts(task)
  const duplicate = { ...start, output: { existingTaskId: 't1' } }
  const original = { ...start, output: { taskId: 't1' } }
  turn.record(isFirst ? duplicate : original)
  turn.record(isFirst ? original : duplicate)
  expect(turn.checked('任务已开。')).toBe('')
  expect(turn.notice()).toBe(chat().taskCreated('发版', 't1'))
})

it('does not promote a duplicate reference without the matching original from this turn', () => {
  const turn = receipts(task)
  turn.record({ ...start, output: { existingTaskId: 't2' } })
  turn.record({ ...start, output: { taskId: 't1' } })
  expect(turn.checked('任务已开。')).toBe('')
  expect(turn.notice()).toBe(chat().taskReceiptUnknown)
  expect(turn.canReview()).toBe(false)
})

it('keeps the useful part of a reply around a false task announcement', () => {
  const turn = receipts()
  const text = '工作目录是 Downloads。任务 `tmyb9xxqrzp4xx` 已开。\n保留源文件。'
  expect(turn.checked(text)).toBe('工作目录是 Downloads。\n保留源文件。')
  expect(turn.notice()).toBe(chat().taskNotStarted)
})

it('requires a real receipt even when a proposed task was accepted by the tool', () => {
  const turn = receipts()
  const proposal = { ...start.input, offer: 'offer', sourceSeq: 1 }
  const question = { question: '发版？', answers: ['确认', '取消'], task: proposal }
  turn.record({ ...stamp, name: 'ask_user', input: question, output: question })
  expect(turn.checked('我已经开始执行了。')).toBe('')
  expect(turn.notice()).toBe(chat().taskPendingApproval)
  expect(turn.canReview()).toBe(false)
})

it('reports a missing approval without treating the block as a task receipt', () => {
  const turn = receipts()
  turn.record({ ...start, output: { needsApproval: true } })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskNeedsApproval)
  expect(turn.canReview()).toBe(false)
})

it('acknowledges a pending approval when the model corrects a blocked request', () => {
  const turn = receipts()
  turn.record({ ...start, output: { needsApproval: true } })
  const proposal = { ...start.input, offer: 'offer', sourceSeq: 1 }
  const question = { question: '发版？', answers: ['确认', '取消'], task: proposal }
  turn.record({ ...stamp, name: 'ask_user', input: question, output: question })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskPendingApproval)
})

it('distinguishes an interrupted launch from the absence of a launch', () => {
  const turn = receipts()
  turn.checked('任务已开。')
  turn.call('start_task', 'unfinished')
  expect(turn.notice()).toBe(chat().taskReceiptUnknown)
  expect(turn.canReview()).toBe(false)
})

it('accepts only the receipt for a corrected start call', () => {
  const turn = receipts(task)
  turn.record({ ...start, input: { title: '发版', brief: '发版' }, output: { error: 'missing botId' } })
  turn.record({ ...start, output: { taskId: 't1' } })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskCreated('发版', 't1'))
})

it('does not claim that all work started after a partial failure', () => {
  const turn = receipts(task)
  turn.record({ ...start, output: { taskId: 't1' } })
  turn.record({ ...start, input: { ...start.input, title: '另一件事' }, output: { error: 'failed' } })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskReceiptMismatch)
})

it('separates two executors who were given the same task when one request failed', () => {
  const turn = receipts(task)
  turn.record({ ...start, input: { ...start.input, botId: 'another' }, output: { error: 'failed' } })
  turn.record({ ...start, output: { taskId: 't1' } })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskReceiptMismatch)
})

it('preserves an explicit explanation that a task failed to start without stacking another notice', () => {
  const turn = receipts()
  turn.record({ ...start, output: { error: 'missing botId' } })
  expect(turn.checked('任务创建失败，缺少执行者。')).toBe('任务创建失败，缺少执行者。')
  expect(turn.notice()).toBeUndefined()
})

it('keeps the original successful report when a duplicate launch was blocked', () => {
  const turn = receipts(task, [{ ...report, status: 'done' }])
  turn.record({ ...start, output: { error: 'already completed' } })
  expect(turn.checked('已核对。')).toBe('已核对。')
  expect(turn.notice()).toBeUndefined()
})

it('reconciles a decision made while the reply was still streaming', () => {
  const decision = { offer: 'offer', isAccepted: true, taskId: 't1' }
  const turn = taskReceipts('chief', {
    task,
    unfinishedTasks: () => [],
    taskDecision: () => ({ kind: 'ask-ignored', ask: 1, seq: 2, at: 2, isAutomatic: true, taskDecision: decision }),
  })
  const proposal = { ...start.input, offer: 'offer', sourceSeq: 1 }
  const question = { question: '发版？', answers: ['确认', '取消'], task: proposal }
  turn.record({ ...stamp, name: 'ask_user', input: question, output: question })
  turn.record({ ...start, output: { error: 'already decided' } })
  expect(turn.checked('任务已开。')).toBe('')
  expect(turn.notice()).toBe(chat().taskCreated('发版', 't1'))
})

it('does not ask for approval again after the user accepted while the answer was streaming', () => {
  const decision = { offer: 'offer', isAccepted: true, taskId: 't1' }
  const turn = taskReceipts('chief', {
    task,
    unfinishedTasks: () => [],
    taskDecision: () => ({ kind: 'ask-ignored', ask: 1, seq: 2, at: 2, isAutomatic: true, taskDecision: decision }),
  })
  const proposal = { ...start.input, offer: 'offer', sourceSeq: 1 }
  const question = { question: '发版？', answers: ['确认', '取消'], task: proposal }
  turn.record({ ...stamp, name: 'ask_user', input: question, output: question })
  expect(turn.preview('请确认。', '请确认。')).toBe(false)
  expect(turn.checked('请确认。')).toBe('')
  expect(turn.notice()).toBe(chat().taskCreated('发版', 't1'))
})

it('keeps a supported cancellation after a rejected call', () => {
  const turn = receipts()
  turn.record({ ...start, output: { error: '用户已取消' } })
  expect(turn.checked('已取消。')).toBe('已取消。')
  expect(turn.notice()).toBeUndefined()
})

it('reports a failed call even after a generic reply that gives no indication of failure', () => {
  const turn = receipts()
  turn.record({ ...start, output: { error: 'invalid credentials' } })
  turn.checked('收到。')
  expect(turn.notice()).toBe(chat().taskStartFailed)
})

it('keeps an invalid tool result separate from a definite launch failure', () => {
  const turn = receipts()
  turn.record({ ...start, output: {} })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskReceiptUnknown)
})

it('rejects an unrelated task record under a different bot', () => {
  const turn = receipts((id) => ({ ...task(id), requestedBy: 'secretary' }))
  turn.record({ ...start, output: { taskId: 't1' } })
  turn.checked('任务已开。')
  expect(turn.notice()).toBe(chat().taskReceiptUnknown)
})

it('allows a promised history lookup fulfilled by a chat tool', () => {
  const turn = receipts()
  turn.checked('我去查一下历史记录。')
  turn.record({ ...stamp, name: 'search_history', input: { query: '日报' }, output: [] })
  expect(turn.checked('找不到这条消息。')).toBe('找不到这条消息。')
  expect(turn.notice()).toBeUndefined()
})

it('does not let a conditional example hide a second sentence that claims work started', () => {
  const turn = receipts()
  const text = '如果有结果会通知你。任务已开。'
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('如果有结果会通知你。')
})

it('represents both running and waiting tasks when only part of the work is running', () => {
  const turn = receipts((id) => task(id, id === 't1' ? 'running' : 'waiting'))
  turn.record({ ...start, output: { taskId: 't1' } })
  turn.record({ ...start, output: { taskId: 't2' } })
  turn.checked('任务已开，都在跑。')
  expect(turn.notice()).toBe([chat().taskCreated('发版', 't1'), chat().taskQueued('发版', 't2')].join('\n'))
})

it('does not claim a queued task has finished before it can run', () => {
  const turn = receipts((id) => task(id, 'waiting'))
  turn.record({ ...start, output: { taskId: 't1', status: 'waiting' } })
  const text = '已合并 PR #1697 并触发发布。'
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('')
  expect(turn.notice()).toBe(chat().taskWaiting)
})

it.each([
  'PR #1697 已合并，release.yml 也触发成功了。',
  '已发版。',
  'report.md 写好了。',
  'The release was successful.',
  'The PR has been merged.',
  'I have written the report.',
])('keeps a false success report for a failed task out of the stream and the transcript (%s)', (text) => {
  const turn = receipts(task, [report])
  expect(turn.preview(text, text)).toBe(false)
  expect(turn.checked(text)).toBe('')
  expect(turn.notice()).toBe(chat().taskResultUnknown)
  expect(turn.canReview()).toBe(false)
})

it('preserves a normal report of a task failure even if it discusses possible completion', () => {
  const turn = receipts(task, [report])
  const text = '没有证据表明 PR 已合并。请先核对远端记录。'
  expect(turn.checked(text)).toBe(text)
  expect(turn.notice()).toBeUndefined()
})

it('preserves verified facts without crediting the failed task in a mixed report', () => {
  const success = { ...report, status: 'done', taskId: 't2', text: 'PR #2 已合并。' } as const
  const turn = receipts(task, [report, success, user('结果呢？')])
  expect(turn.checked('PR #2 已合并。PR #1 已合并。')).toBe(success.text)
  expect(turn.notice()).toBe(chat().taskResultUnknown)
})

it('does not present an unrelated running task as the requested one', () => {
  const turn = taskReceipts(
    'chief',
    { task, taskDecision: () => undefined, unfinishedTasks: () => [task(previousId)] },
    [user('日报任务进度如何？')],
  )
  expect(turn.checked('日报任务正在执行。')).toBe('')
  expect(turn.notice()).toBe(chat().taskStatusUnknown)
})

it('does not treat a file translation job as a translation of a launch claim', () => {
  const turn = receipts(undefined, [user('翻译这份文档并保存到 report.md')])
  expect(turn.checked('我已启动一个任务。')).toBe('')
  expect(turn.notice()).toBe(chat().taskNotStarted)
})

it('does not extract a success claim from a negative finding in a simultaneous finished task', () => {
  const inspection = { ...report, status: 'done', taskId: 't2', text: '没有证据表明 PR #1 已合并。' } as const
  const turn = receipts(task, [report, inspection, user('结果呢？')])
  expect(turn.checked('PR #1 已合并。')).toBe('')
  expect(turn.notice()).toBe(chat().taskResultUnknown)
})
