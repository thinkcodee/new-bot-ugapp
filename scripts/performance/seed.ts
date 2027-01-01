import { createStore, type Store } from '../../harness/store'
import type { EntryInput } from '../../harness/types'
import { MAIN_BOT_ID, PALETTE, PICKER_SHAPES } from '../../shared/bot'
import { MAX_CREATED_BOTS, SidebarState } from '../../shared/sidebar'

const ACTIVE_BOTS = 5

export function seed(store: Store, profile: { bots: number; entries: number }): string[] {
  const { bots, entries } = profile
  if (
    !Number.isSafeInteger(bots) ||
    bots < 1 ||
    bots > MAX_CREATED_BOTS + 1 ||
    !Number.isSafeInteger(entries) ||
    entries < bots
  )
    throw new Error('Choose a valid bot count and at least one entry per bot')
  const ids = Array.from({ length: bots }, (_, index) => (index ? `bot${index}` : MAIN_BOT_ID))
  if (store.sidebar() || store.get().roster.length || ids.some((id) => store.lastEntry(id)))
    throw new Error('Seed only an empty performance database')
  store.saveSidebar(
    SidebarState.parse({
      bots: ids.map((id, index) => ({
        id,
        name: `测试助手 ${index}`,
        shape: PICKER_SHAPES[index % PICKER_SHAPES.length],
        color: PALETTE[index % PALETTE.length].value,
      })),
      pinned: ids.slice(0, 2),
      sections: [{ id: 'team', name: '项目组', collapsed: false }],
      placement: Object.fromEntries(ids.slice(2).map((id) => [id, 'team'])),
    }),
  )
  store.update((state) => ({ ...state, onboardedAt: Date.now() }))
  const perActive = Math.min(2 * Math.floor(entries / bots), 1 + Math.floor((entries - bots) / ACTIVE_BOTS))
  let remaining = entries
  for (const [index, id] of ids.entries()) {
    const isActive = bots > ACTIVE_BOTS * 2 && index < ACTIVE_BOTS
    const count = isActive ? perActive : Math.ceil(remaining / (bots - index))
    writeChat(store, id, count)
    remaining -= count
  }
  return ids
}

export function seedDatabase(file: string, workload: { bots: number; entries: number }) {
  const store = createStore(file)
  try {
    seed(store, workload)
  } finally {
    store.close()
  }
}

const ENTRIES_PER_REVIEW = 20
const LONG_REPORT = [
  '## 验收记录',
  '',
  '| 组件 | 检查结果 | 备注 |',
  '| --- | --- | --- |',
  ...Array.from({ length: 6 }, (_, index) => `| 项目 ${index + 1} | 通过 | 与上次记录一致，保留现有配置 |`),
  '',
  '### 后续计划',
  '',
  ...Array.from(
    { length: 6 },
    (_, index) => `- **第 ${index + 1} 组** 已核对更新范围，下一次检查时继续跟进待处理的记录并补充说明。`,
  ),
].join('\n')

function writeChat(store: Store, botId: string, count: number) {
  const history: EntryInput[] = Array.from({ length: count % ENTRIES_PER_REVIEW }, (_, index) =>
    index % 2 ? { kind: 'bot', text: '准备完成。' } : { kind: 'user', text: '请准备验收。' },
  )
  const reviews = Math.floor(count / ENTRIES_PER_REVIEW)
  const now = Date.now()
  store.transaction(() => {
    for (let review = 1; review <= reviews; review++) {
      const taskId = `${botId}-review-${review}`
      const title = `核对第 ${review} 批更新`
      const endedAt = now - (reviews - review) * 60_000
      store.saveTask({
        id: taskId,
        botId,
        requestedBy: botId,
        source: { kind: 'chat' },
        title,
        status: 'done',
        statusText: '',
        createdAt: endedAt - 10_000,
        endedAt,
      })
      const isLatest = review === reviews
      history.push(...reviewEntries(history.length, taskId, title, isLatest, isLatest || review % 4 === 0))
    }
  })
  history[count - 1] = { kind: 'bot', text: `End of chat ${botId} done` }
  store.appendTurn(botId, 'performance', history)
}

function reviewEntries(
  previous: number,
  taskId: string,
  title: string,
  isLatest: boolean,
  hasTable: boolean,
): EntryInput[] {
  const question = '下一批要继续检查吗？'
  const entries: EntryInput[] = [
    { kind: 'user', text: title, attachments: [`uploads/${taskId}.csv`] },
    { kind: 'tool', name: 'start_task', input: { title }, output: { taskId } },
    { kind: 'bot', text: '开始核对，稍后给你汇总。' },
    { kind: 'task-result', taskId, title, status: 'done', isRoutine: false, text: '已检查，六组更新都符合要求。' },
    { kind: 'bot', text: `**${title}** 已完成。\n\n- 数据格式一致\n- 无需修改配置` },
    { kind: 'user', text: '之前还有遗漏吗？' },
    { kind: 'tool', name: 'read_history', input: {}, output: '上次验收已通过。'.repeat(24) },
    { kind: 'bot', text: '没有，之前几次的验收记录都已补齐。' },
    { kind: 'user', text: '汇总一下结果。' },
    { kind: 'bot', text: hasTable ? LONG_REPORT : '本批验收通过。' },
    { kind: 'user', text: '有要复核的地方吗？' },
    { kind: 'bot', text: '暂无。' },
    { kind: 'user', text: '和上批相比呢？' },
    { kind: 'bot', text: '保留了上批的配置，更换了两个组件。' },
    { kind: 'user', text: '下批有什么计划？' },
    { kind: 'tool', name: 'ask_user', output: { question, answers: ['继续', '暂停'] } },
  ]
  entries.push(
    {
      kind: 'user',
      text: isLatest ? '先说说建议。' : '继续',
      quote: isLatest ? undefined : { seq: previous + entries.length, text: question },
    },
    { kind: 'bot', text: '建议先核对更新范围，再逐项验收。' },
    { kind: 'user', text: '收到。' },
    { kind: 'bot', text: '好的。' },
  )
  return entries
}
