import { cleanup, fireEvent, render, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import { MAIN_BOT, type Bot } from '../../shared/bot'
import type { Entry } from '../../shared/bridge'
import type { Collaboration } from '../../shared/collaboration'
import { TasksContext } from '../TasksContext'
import { DEMO_SIDEBAR } from '../demo/demoData'
import { EMPTY_THREAD, type Thread } from '../harnessState'
import { NavigationContext } from '../NavigationContext'
import { ChatView } from './ChatView'
import { createDrafts } from './drafts'
import { createStreamedReplies } from './streamedReplies'

afterEach(() => {
  cleanup()
  Reflect.deleteProperty(globalThis, 'IntersectionObserver')
})
// jsdom loads no Tailwind: the box needs its line height to tell one line from several
document.head.insertAdjacentHTML('beforeend', '<style>[role="textbox"] { line-height: 24px }</style>')

function renderChat(
  entries: Entry[],
  queued: string[] = [],
  focus?: { seq: number; query?: string; nonce: number },
  hasHistory = true,
  beforeSeq?: number,
  collaborations?: Collaboration[],
) {
  const onLoadEarlier = vi.fn(async (_through?: number) => true)
  const drafts = createDrafts()
  const streamedReplies = createStreamedReplies()
  const onSend = vi.fn(() => true)
  const onDelete = vi.fn()
  const navigation = {
    openBot: vi.fn(),
    openMessage: vi.fn(),
    openFlow: vi.fn(),
    openFlows: vi.fn(),
    openDuty: vi.fn(),
    openSkill: vi.fn(),
    openSkillFiles: vi.fn(),
    openMiniApp: vi.fn(),
    openTask: vi.fn(),
  }
  const view = (thread: Thread, bot: Bot, currentFocus = focus) => (
    <NavigationContext value={navigation}>
      <TasksContext
        value={{
          collaborations,
          runningLimit: 1,
          mainModel: null,
          taskConclusion: vi.fn(),
          taskOf: vi.fn(),
          processOf: vi.fn(),
          stop: vi.fn(),
          amend: vi.fn(),
        }}
      >
        <ChatView
          bot={bot}
          sidebar={DEMO_SIDEBAR}
          thread={thread}
          focus={currentFocus}
          streamedReplies={streamedReplies}
          sendKey="enter"
          attachmentUrl={(path) => path}
          onOpenFile={() => {}}
          onSend={onSend}
          onStopReply={() => {}}
          onLoadEarlier={onLoadEarlier}
          onDelete={onDelete}
          thumbUrl={() => ''}
          viewing={undefined}
          drafts={drafts}
          island={() => null}
          isPanelOpen={false}
          onTogglePanel={() => {}}
          onUploadSkill={vi.fn()}
          onIgnoreAsk={async () => true}
        />
      </TasksContext>
    </NavigationContext>
  )
  const initial = { ...EMPTY_THREAD, entries, queued, hasHistory: true }
  const { rerender } = render(view({ ...initial, hasHistory, beforeSeq }, MAIN_BOT))
  return {
    user: userEvent.setup(),
    drafts,
    onSend,
    onDelete,
    navigation,
    onLoadEarlier,
    updatePage: (entries: Entry[], beforeSeq: number, hasHistory = true) =>
      rerender(view({ ...initial, entries, beforeSeq, hasHistory }, MAIN_BOT)),
    update: (entries: Entry[], queued: string[] = [], bot = MAIN_BOT, nextFocus = focus) =>
      rerender(view({ ...initial, entries, queued }, bot, nextFocus)),
  }
}

function mockViewport() {
  Object.defineProperty(globalThis, 'IntersectionObserver', {
    configurable: true,
    value: vi.fn(function observer() {
      return { observe() {}, disconnect() {} }
    }),
  })
}

const transcript = Array.from(
  { length: 120 },
  (_, index): Entry => ({
    kind: 'user',
    seq: index + 1,
    at: index + 1,
    text: `第 ${index + 1} 条`,
  }),
)

it('opens a long chat at its tail and can jump straight to an unmounted search hit', () => {
  mockViewport()
  const { update } = renderChat(transcript)
  expect(screen.getByText('第 120 条')).toBeInTheDocument()
  expect(screen.queryByText('第 1 条')).not.toBeInTheDocument()
  update(transcript, [], MAIN_BOT, { seq: 1, nonce: 1 })
  expect(screen.getByText('第 1 条')).toBeInTheDocument()
  update(transcript, [], MAIN_BOT, { seq: 56, nonce: 2 })
  expect(screen.getByText('第 56 条')).toBeInTheDocument()
})

it('keeps keyboard focus on the first message as a 33rd message starts a new page', () => {
  mockViewport()
  const { update } = renderChat(transcript.slice(0, 32))
  const first = screen.getAllByRole('button', { name: '更多' })[0]
  first.focus()
  update(transcript.slice(0, 33))
  expect(first).toHaveFocus()
  expect(screen.getByText('第 33 条')).toBeInTheDocument()
})

it('does not treat preview pages as the beginning of the full history', () => {
  mockViewport()
  const { update } = renderChat(transcript.slice(-32), [], undefined, false)
  expect(screen.getByText('第 120 条')).toBeInTheDocument()
  update(transcript)
  expect(screen.queryByText('第 1 条')).not.toBeInTheDocument()
  expect(screen.getByText('第 120 条')).toBeInTheDocument()
})

it('selects and deletes the full transcript even when only a window is mounted', async () => {
  mockViewport()
  const { user, onDelete } = renderChat(transcript)
  expect(screen.queryByText('第 1 条')).not.toBeInTheDocument()
  await user.click(screen.getAllByRole('button', { name: '更多' })[0])
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  await user.keyboard('{Control>}a{/Control}')
  const bar = screen.getByRole('toolbar', { name: '多选操作' })
  expect(bar).toHaveTextContent('已选 120 条')
  await user.click(within(bar).getByRole('button', { name: '删除' }))
  await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: '删除' }))
  expect(onDelete).toHaveBeenCalledWith(transcript.map((entry) => entry.seq))
})

it('deletes only visible picks in chat order after a selected message disappears and a new one arrives', async () => {
  const entries: Entry[] = [
    { kind: 'user', seq: 1, at: 1, text: '开头' },
    { kind: 'bot', seq: 3, at: 3, text: '中间' },
    { kind: 'user', seq: 5, at: 5, text: '最后' },
  ]
  const { user, update, onDelete } = renderChat(entries)
  const messages = within(screen.getByTestId('messages'))
  await user.click(messages.getAllByRole('button', { name: '更多' })[2])
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  await user.click(messages.getAllByRole('checkbox')[0])
  update([...entries.slice(1), { kind: 'bot', seq: 7, at: 7, text: '新回复' }])
  const bar = screen.getByRole('toolbar', { name: '多选操作' })
  expect(bar).toHaveTextContent('已选 1 条')
  const rows = messages.getAllByRole('checkbox')
  expect(rows[1]).toBeChecked()
  expect(rows[2]).not.toBeChecked()
  await user.click(rows[0])
  await user.click(within(bar).getByRole('button', { name: '删除' }))
  const dialog = screen.getByRole('dialog', { name: '删除 2 条消息？' })
  await user.click(within(dialog).getByRole('button', { name: '删除' }))
  expect(onDelete).toHaveBeenCalledWith([3, 5])
})

it('recalls user and queued text while skipping replies and attachment-only messages', async () => {
  const { user } = renderChat(
    [
      { kind: 'user', seq: 1, at: 1, text: '第一条' },
      { kind: 'bot', seq: 2, at: 2, text: 'Bot 的回复' },
      { kind: 'user', seq: 3, at: 3, text: '', attachments: ['uploads/note.txt'] },
      { kind: 'from-bot', seq: 4, at: 4, from: 'secretary', text: '其他 Bot 的任务' },
      { kind: 'user', seq: 5, at: 5, text: '最近一条' },
    ],
    ['排队的第一条', '排队的第二条'],
  )
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('排队的第二条')
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('排队的第一条')
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('最近一条')
  await user.keyboard('{arrowup}{arrowup}')
  expect(input).toHaveTextContent('第一条')
})

it('marks an interrupted queued message as unsent and lets the user recall its text', async () => {
  const { user, onSend } = renderChat([{ kind: 'unsent', seq: 1, at: 1, text: '改成内部版' }])
  expect(screen.getByText('改成内部版')).toBeInTheDocument()
  expect(screen.getByText(/排队时中断/)).toBeInTheDocument()
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('改成内部版')
  expect(onSend).not.toHaveBeenCalled()
})

it('starts browsing the new bot history after switching bots and keeps their drafts separate', async () => {
  const { user, update, drafts } = renderChat([{ kind: 'user', seq: 1, at: 1, text: '主 Bot 的历史' }])
  const other = DEMO_SIDEBAR.bots.find((bot) => bot.id !== MAIN_BOT.id)
  if (!other) throw new Error('The demo needs a second bot')
  await user.click(screen.getByRole('textbox'))
  await user.keyboard('{arrowup}')
  update([{ kind: 'user', seq: 1, at: 1, text: '另一个 Bot 的历史' }], [], other)
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('另一个 Bot 的历史')
  expect(drafts.of(MAIN_BOT.id).text).toBe('主 Bot 的历史')
  expect(drafts.of(other.id).text).toBe('另一个 Bot 的历史')
})

it('keeps the browsing position stable when a newer message arrives', async () => {
  const entries: Entry[] = [
    { kind: 'user', seq: 1, at: 1, text: '较早的' },
    { kind: 'user', seq: 2, at: 2, text: '原来最新的' },
  ]
  const { user, update } = renderChat(entries)
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}')
  update([...entries, { kind: 'user', seq: 3, at: 3, text: '新来的' }])
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('较早的')
  await user.keyboard('{arrowdown}{arrowdown}{arrowup}')
  expect(input).toHaveTextContent('新来的')
})

it('does not restore the old attachments and quote when a message is recalled and sent', async () => {
  const { user, onSend } = renderChat([
    { kind: 'bot', seq: 1, at: 1, text: '旧问题' },
    {
      kind: 'user',
      seq: 2,
      at: 2,
      text: '以前的回答',
      quote: { seq: 1, text: '旧问题' },
      attachments: ['uploads/old.txt'],
    },
  ])
  await user.click(screen.getByRole('textbox'))
  await user.keyboard('{arrowup}{enter}')
  expect(onSend).toHaveBeenCalledWith('以前的回答', [], null, undefined)
})

it('recalls a message sent several times in a row once', async () => {
  const { user } = renderChat([
    { kind: 'user', seq: 1, at: 1, text: '更早的' },
    { kind: 'user', seq: 2, at: 2, text: '继续' },
    { kind: 'user', seq: 3, at: 3, text: '继续' },
  ])
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}{arrowup}')
  expect(input).toHaveTextContent('更早的')
})

it('does not recall what a mini app sent for the user', async () => {
  const { user } = renderChat([
    { kind: 'user', seq: 1, at: 1, text: '自己写的' },
    {
      kind: 'user',
      seq: 2,
      at: 2,
      text: '记录今天的训练',
      miniApp: { id: 'app', name: '训练记录', version: 1, isSentByApp: true },
    },
  ])
  const input = screen.getByRole('textbox')
  await user.click(input)
  await user.keyboard('{arrowup}')
  expect(input).toHaveTextContent('自己写的')
})

it('highlights an exact phrase with spaces as one span instead of marking stray single characters', () => {
  Element.prototype.scrollIntoView = vi.fn()
  const entries: Entry[] = [
    { kind: 'bot', seq: 1, at: 1, text: '作者 19:40 推送，已在接口处补注释，现 4 提交 17 文件，142 过' },
  ]
  renderChat(entries, [], { seq: 1, query: '释，现 4 提', nonce: 1 })
  const focused = screen.getByText('释，现 4 提').closest('[data-focused]')
  const marks = focused?.querySelectorAll('mark[data-search-match]') ?? []
  expect([...marks].map((mark) => mark.textContent)).toEqual(['释，现 4 提'])
})

it('marks and scrolls the focused message into view once it appears, highlighting matched terms in yellow', () => {
  const scrollIntoView = vi.fn()
  Element.prototype.scrollIntoView = scrollIntoView
  const entries: Entry[] = [
    { kind: 'user', seq: 1, at: 1, text: '第一条消息' },
    { kind: 'bot', seq: 2, at: 2, text: '这里是 **要定位的那条回复** 和 `指示点` 内容' },
  ]
  const { update } = renderChat([], [], { seq: 2, query: '定位 指示点', nonce: 1 })
  expect(scrollIntoView).not.toHaveBeenCalled()

  update(entries, [], MAIN_BOT, { seq: 2, query: '定位 指示点', nonce: 1 })
  const focused = screen.getByText('定位').closest('[data-focused]')
  expect(focused).toBeInTheDocument()
  const marks = focused?.querySelectorAll('mark[data-search-match]') ?? []
  expect([...marks].map((mark) => mark.textContent)).toEqual(['定位', '指示点'])
  expect(scrollIntoView).toHaveBeenCalledWith({ block: 'center' })
  expect(screen.getByText('第一条消息').closest('[data-focused]')).toBeNull()
})

it('starts a free-text reply to one pending question without sending until the user is ready', async () => {
  const { user, onSend } = renderChat([
    { kind: 'tool', name: 'ask_user', seq: 1, at: 1, output: { question: '补日报吗？', answers: ['补', '不补'] } },
    { kind: 'tool', name: 'ask_user', seq: 2, at: 2, output: { question: '换方案吗？', answers: ['换', '不换'] } },
  ])
  await user.click(screen.getByRole('button', { name: '回复「换方案吗？」' }))
  expect(screen.getByRole('textbox', { name: '回复…' })).toHaveFocus()
  expect(onSend).not.toHaveBeenCalled()
  await user.keyboard('等明天开完会再决定{enter}')
  expect(onSend).toHaveBeenCalledWith('等明天开完会再决定', [], 2, expect.any(Function))
})

it('opens a page of long Markdown replies without mounting a screenful of offscreen tables', () => {
  mockViewport()
  const replies = Array.from(
    { length: 32 },
    (_, index): Entry => ({
      kind: 'bot',
      seq: index + 1,
      at: index + 1,
      text: `Report ${index + 1}\n\n| first | second |\n| - | - |\n${'| **contents** | more |\n'.repeat(48)}`,
    }),
  )
  renderChat(replies)
  expect(screen.getByText('Report 32')).toBeInTheDocument()
  expect(screen.queryByText('Report 20')).not.toBeInTheDocument()
})

it('does not read older messages at the bottom but requests a page near the top', () => {
  const { onLoadEarlier, updatePage } = renderChat(transcript.slice(-13), [], undefined, true, 108)
  const scroll = screen.getByTestId('messages').closest('[data-chat-scroll]')
  if (!(scroll instanceof HTMLElement)) throw new Error('Missing scroll area')
  Object.defineProperties(scroll, { scrollHeight: { value: 3000 }, clientHeight: { value: 600 } })
  scroll.scrollTop = 2400
  fireEvent.scroll(scroll)
  expect(onLoadEarlier).not.toHaveBeenCalled()
  scroll.scrollTop = 180
  fireEvent.scroll(scroll)
  expect(onLoadEarlier).toHaveBeenCalledWith()
  const first = screen.getAllByRole('button', { name: '更多' })[0]
  first.focus()
  updatePage(transcript.slice(-35), 86)
  expect(first).toHaveFocus()
  expect(screen.getByText('第 86 条')).toBeInTheDocument()
})

it('offers earlier history even if the current page fits without scrolling', async () => {
  const { user, onLoadEarlier } = renderChat(transcript.slice(-2), [], undefined, true, 119)
  await user.click(screen.getByRole('button', { name: '加载更早的消息' }))
  expect(onLoadEarlier).toHaveBeenCalledWith()
})

it('requests the missing search hit once, then focuses it when history arrives', () => {
  mockViewport()
  const scrollIntoView = vi.fn()
  Element.prototype.scrollIntoView = scrollIntoView
  const { update, onLoadEarlier } = renderChat(transcript.slice(-16), [], { seq: 9, nonce: 1 }, true, 105)
  expect(onLoadEarlier).toHaveBeenCalledWith(9)
  expect(scrollIntoView).not.toHaveBeenCalled()
  update(transcript)
  expect(screen.getByText('第 9 条').closest('[data-focused]')).toBeInTheDocument()
  expect(scrollIntoView).toHaveBeenCalledOnce()
  expect(onLoadEarlier).toHaveBeenCalledOnce()
})

it('keeps a partial selection safe until select-all can include earlier pages', async () => {
  mockViewport()
  const { update, user, onLoadEarlier, onDelete } = renderChat(transcript.slice(-16), [], undefined, true, 105)
  await user.click(screen.getAllByRole('button', { name: '更多' })[0])
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  expect(onLoadEarlier).not.toHaveBeenCalled()
  await user.keyboard('{Control>}a{/Control}')
  expect(onLoadEarlier).toHaveBeenCalledWith(0)
  const bar = screen.getByRole('toolbar', { name: '多选操作' })
  expect(within(bar).getByRole('button', { name: '删除' })).toBeDisabled()
  update(transcript)
  expect(bar).toHaveTextContent('已选 120 条')
  await user.click(within(bar).getByRole('button', { name: '删除' }))
  await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: '删除' }))
  expect(onDelete).toHaveBeenCalledWith(transcript.map((entry) => entry.seq))
})

it('cancels a pending select-all when leaving multi-selection', async () => {
  const { update, user, onLoadEarlier } = renderChat(transcript.slice(-1), [], undefined, true, 120)
  await user.click(screen.getByRole('button', { name: '更多' }))
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  await user.keyboard('{Control>}a{/Control}{Escape}')
  expect(onLoadEarlier).toHaveBeenCalledWith(0)
  update(transcript)
  expect(screen.queryByRole('toolbar', { name: '多选操作' })).not.toBeInTheDocument()
})

it('recalls older user text once the user reaches the edge of the current page', async () => {
  const { update, user, onLoadEarlier } = renderChat(transcript.slice(-1), [], undefined, true, 120)
  const editor = screen.getByRole('textbox')
  await user.click(editor)
  await user.keyboard('{arrowup}')
  expect(onLoadEarlier).not.toHaveBeenCalled()
  await user.keyboard('{arrowup}')
  expect(onLoadEarlier).toHaveBeenCalledWith(0)
  update(transcript)
  expect(editor).toHaveTextContent('第 119 条')
  await user.keyboard('{arrowdown}')
  expect(editor).toHaveTextContent('第 120 条')
})

it('does not clobber edits made while earlier texts are being fetched', async () => {
  const { update, user, onLoadEarlier } = renderChat(
    [{ kind: 'bot', seq: 121, at: 121, text: '最近回复' }],
    [],
    undefined,
    true,
    121,
  )
  const editor = screen.getByRole('textbox')
  await user.click(editor)
  await user.keyboard('{arrowup}')
  expect(onLoadEarlier).toHaveBeenCalledWith(0)
  await user.keyboard('正在编辑')
  update(transcript)
  expect(editor).toHaveTextContent('正在编辑')
})

it('preserves the page of a focused row when every message has a time divider', () => {
  const entries = transcript.map((entry) => ({ ...entry, at: entry.at * 1_400_000 }))
  const { updatePage } = renderChat(entries.slice(43, 65), [], undefined, true, 44)
  const first = screen.getAllByRole('button', { name: '更多' })[0]
  first.focus()
  updatePage(entries.slice(11, 65), 12)
  expect(first).toHaveFocus()
})

it('opens activity instead of looking for a deleted handoff request before the current page', async () => {
  const { user, navigation, onLoadEarlier } = renderChat(transcript.slice(-2), [], undefined, true, 119, [
    {
      kind: 'follow-up',
      id: 'old',
      from: MAIN_BOT.id,
      to: 'secretary',
      sourceSeq: 1,
      isSourceDeleted: true,
      createdAt: 1,
      updatedAt: 2,
      request: '跟进',
      title: '周报',
      condition: { kind: 'time', at: 1 },
      status: 'review',
    },
  ])
  await user.click(screen.getByRole('button', { name: '1 项交接等你确认' }))
  expect(navigation.openTask).toHaveBeenCalledWith(null)
  expect(navigation.openMessage).not.toHaveBeenCalled()
  expect(onLoadEarlier).not.toHaveBeenCalled()
})

it('preserves an expanded report group when earlier results merge into it', async () => {
  const reports = [1, 3, 5, 7].flatMap((seq): Entry[] => {
    const taskId = 'task-' + seq
    return [
      { seq, at: seq, kind: 'task-result', taskId, title: '测试', status: 'done', isRoutine: true, text: '结论' },
      {
        seq: seq + 1,
        at: seq + 1,
        kind: 'bot',
        text: '巡检回复' + seq,
        routineReport: { taskId, routineId: 'r1', kind: 'unchanged' },
      },
    ]
  })
  const { user, update } = renderChat(reports.slice(-4), [], undefined, true, 5)
  await user.click(screen.getByRole('button', { name: /连续 2 轮无变化/ }))
  expect(screen.getByText('巡检回复5')).toBeInTheDocument()
  update(reports)
  expect(screen.getByRole('button', { name: /连续 4 轮无变化/, expanded: true })).toBeInTheDocument()
  expect(screen.getByText('巡检回复5')).toBeInTheDocument()
  await user.click(screen.getByRole('button', { name: /连续 4 轮无变化/ }))
  expect(screen.queryByText('巡检回复5')).not.toBeInTheDocument()
})

it('waits for the first page before requesting an earlier search hit', () => {
  const { onLoadEarlier, updatePage } = renderChat([], [], { seq: 10, nonce: 5 }, false)
  expect(onLoadEarlier).not.toHaveBeenCalled()
  updatePage(transcript.slice(-16), 105)
  expect(onLoadEarlier).toHaveBeenCalledWith(10)
  updatePage(transcript.slice(-32), 89)
  expect(onLoadEarlier).toHaveBeenCalledOnce()
})

it('returns through consecutive mentions one chat at a time without rereading cached history', async () => {
  const [chief, secretary, repo] = DEMO_SIDEBAR.bots
  const mention = (bot: Bot): Entry[] => [{ kind: 'bot', seq: 1, at: 1, text: `[助手](bot:${bot.id})` }]
  const { user, update, navigation, onLoadEarlier } = renderChat(mention(secretary))
  await user.click(screen.getByRole('button', { name: secretary.name }))
  update(mention(repo), [], secretary)
  await user.click(screen.getByRole('button', { name: repo.name }))
  update([], [], repo)

  await user.click(screen.getByRole('button', { name: `返回 ${secretary.name}` }))
  expect(navigation.openBot).toHaveBeenLastCalledWith(secretary.id)
  update(mention(repo), [], secretary)
  await user.click(screen.getByRole('button', { name: `返回 ${chief.name}` }))
  expect(navigation.openBot).toHaveBeenLastCalledWith(chief.id)
  update(mention(secretary))
  expect(screen.queryByRole('button', { name: /^返回/ })).not.toBeInTheDocument()
  expect(onLoadEarlier).not.toHaveBeenCalled()
})

it('restores the earlier page on return from a mention even after a cache eviction', async () => {
  const other = DEMO_SIDEBAR.bots[1]
  const entries: Entry[] = [{ kind: 'bot', seq: 42, at: 42, text: `[助手](bot:${other.id})` }]
  const { update, updatePage, onLoadEarlier, user } = renderChat(entries, [], undefined, true, 42)
  await user.click(screen.getByRole('button', { name: other.name }))
  update([], [], other)
  await user.click(screen.getByRole('button', { name: /^返回/ }))
  updatePage([], 105, false)
  expect(onLoadEarlier).not.toHaveBeenCalled()
  updatePage(transcript.slice(-16), 105)
  expect(onLoadEarlier).toHaveBeenCalledWith()
  updatePage(transcript.slice(-32), 89)
  expect(onLoadEarlier).toHaveBeenCalledTimes(2)
  updatePage(transcript.slice(-80), 41)
  expect(onLoadEarlier).toHaveBeenCalledTimes(2)
})

it('keeps the current picks and allows retry if reading earlier messages fails', async () => {
  const { user, onLoadEarlier, update } = renderChat(transcript.slice(-2), [], undefined, true, 119)
  onLoadEarlier.mockResolvedValueOnce(false)
  await user.click(screen.getAllByRole('button', { name: '更多' })[0])
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  await user.keyboard('{Control>}a{/Control}')
  const bar = screen.getByRole('toolbar', { name: '多选操作' })
  expect(bar).toHaveTextContent('已选 1 条')
  await user.click(within(bar).getByRole('button', { name: '全选' }))
  expect(onLoadEarlier).toHaveBeenCalledTimes(2)
  update(transcript)
  expect(bar).toHaveTextContent('已选 120 条')
})

const chartMessage = {
  kind: 'bot',
  seq: 1,
  at: 1,
  text: '延迟偏高。\n\n```nb-chart\n{"kind":"range","rows":[{"label":"首字延迟","unit":"ms","value":680,"min":0,"max":1000,"low":0,"high":500}]}\n```',
} satisfies Entry

it('copies the readable values of an illustrated bot reply', async () => {
  const { user } = renderChat([chartMessage])
  await user.click(screen.getByRole('button', { name: '更多' }))
  await user.click(screen.getByRole('menuitem', { name: '复制' }))
  const copied = await navigator.clipboard.readText()
  expect(copied).toContain('首字延迟 680 ms')
  expect(copied).not.toContain('nb-chart')
})

it('keeps user code verbatim when copying a selection that includes a bot chart', async () => {
  const { user } = renderChat([chartMessage, { ...chartMessage, kind: 'user', seq: 2 }])
  await user.click(screen.getAllByRole('button', { name: '更多' })[0])
  await user.click(screen.getByRole('menuitem', { name: '多选' }))
  await user.click(screen.getByRole('button', { name: '全选' }))
  await user.click(screen.getByRole('button', { name: '复制' }))
  const copied = await navigator.clipboard.readText()
  expect(copied).toContain('首字延迟 680 ms')
  expect(copied).toContain(chartMessage.text)
  expect(copied.match(/nb-chart/g)).toHaveLength(1)
})

it('quotes the readings instead of the chart markup', async () => {
  const { user, drafts } = renderChat([chartMessage])
  await user.click(screen.getByRole('button', { name: '回复' }))
  const quote = drafts.of(MAIN_BOT.id).quote
  expect(quote?.text).toContain('首字延迟 680 ms')
  expect(quote?.text).not.toContain('nb-chart')
})

it('returns to the same visible message after the original window is replaced with a longer history', async () => {
  const other = DEMO_SIDEBAR.bots[1]
  const entries = transcript.map(
    (entry): Entry => (entry.seq === 48 ? { kind: 'bot', seq: 48, at: 48, text: `[助手](bot:${other.id})` } : entry),
  )
  const { user, update, updatePage } = renderChat(entries.slice(40), [], undefined, true, 41)
  const scroll = screen.getByTestId('messages').closest('[data-chat-scroll]')
  if (!(scroll instanceof HTMLElement)) throw new Error('Missing scroll area')
  let start = 41
  Object.defineProperties(scroll, { scrollHeight: { get: () => (121 - start) * 100 }, clientHeight: { value: 600 } })
  const rect = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (
    this: HTMLElement,
  ) {
    const seq = Number(this.dataset.messageSeq)
    return new DOMRect(0, seq ? (seq - start) * 100 - scroll.scrollTop : 0, 600, seq ? 100 : 600)
  })
  try {
    scroll.scrollTop = 725
    fireEvent.scroll(scroll)
    await user.click(screen.getByRole('button', { name: other.name }))
    update([], [], other)
    await user.click(screen.getByRole('button', { name: /^返回/ }))
    updatePage([], 105, false)
    start = 105
    updatePage(entries.slice(-16), 105)
    start = 1
    update(entries)
    expect(scroll.scrollTop).toBe(4725)
  } finally {
    rect.mockRestore()
  }
})
