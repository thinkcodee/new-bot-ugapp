import { act, cleanup, fireEvent, screen, within } from '@testing-library/react'
import { afterEach, expect, it, vi } from 'vitest'
import { renderDemoApp } from '../demo/renderDemoApp'

afterEach(() => {
  cleanup()
  localStorage.clear()
})

const QUESTION = /^第三天下午要不要订岚山小火车/
const answerBox = () => screen.getByRole('textbox', { name: '写下你的回答…' })

/** The travel bot's chat, where one question waits; tail: the resting island's button naming it, not its line in the chat. */
async function openTravelChat() {
  const app = renderDemoApp()
  const travel = await screen.findByRole('button', { name: /旅行计划/ })
  await app.user.click(travel)
  const messages = screen.getByTestId('messages')
  const tail = () =>
    screen.queryAllByRole('button', { name: QUESTION }).find((button) => !messages.contains(button)) ?? null
  return { ...app, travel, messages, tail }
}

it('shows in the sidebar that a bot waits on the user, until the user answers on the island', async () => {
  const { user, travel, tail } = await openTravelChat()
  expect(within(travel).getByText('等你决定 · 1 件')).toBeInTheDocument()
  await user.click(tail() ?? document.body)
  await user.click(screen.getByRole('button', { name: '先不订' }))
  expect(within(travel).queryByText('等你决定 · 1 件')).not.toBeInTheDocument()
})

it('answers a question with one click on the island, sent as a reply quoting it', async () => {
  const { user, messages, tail } = await openTravelChat()
  await user.click(tail() ?? document.body)
  await user.click(screen.getByRole('button', { name: '订下午 2 点那班' }))
  expect(await within(messages).findByText('你选了「订下午 2 点那班」')).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: '先不订' })).not.toBeInTheDocument()
  expect(tail()).toBeNull()
})

it('sends an original answer quoting the question without disturbing the chat draft', async () => {
  const { user, messages, tail } = await openTravelChat()
  const chat = screen.getByRole('textbox', { name: /说点什么/ })
  await user.type(chat, '明天的行程')
  await user.click(tail() ?? document.body)
  await user.type(answerBox(), '  改坐游船  {enter}')
  expect(await within(messages).findByText('你没选，直接回了')).toBeInTheDocument()
  expect(within(messages).getByText('改坐游船')).toBeInTheDocument()
  expect(within(messages).getByText(QUESTION)).toBeInTheDocument()
  expect(chat).toHaveTextContent('明天的行程')
  expect(tail()).toBeNull()
})

it('keeps the answer on the card through blank submits, IME confirmation and line breaks', async () => {
  const { user, tail } = await openTravelChat()
  await user.click(tail() ?? document.body)
  await user.type(answerBox(), '  {enter}')
  expect(screen.getByRole('button', { name: '发送回答' })).toBeDisabled()
  await user.type(answerBox(), '周五')
  fireEvent.keyDown(answerBox(), { key: 'Enter', isComposing: true })
  await user.keyboard('{Shift>}{enter}{/Shift}下午再决定')
  expect(answerBox()).toHaveValue('  周五\n下午再决定')
})

it('uses the configured send shortcut and keeps plain Enter for a newline', async () => {
  localStorage.setItem('app:preferences', JSON.stringify({ sendKey: 'mod-enter' }))
  const { user, messages, tail } = await openTravelChat()
  await user.click(tail() ?? document.body)
  await user.type(answerBox(), '等等{enter}看看天气')
  expect(answerBox()).toHaveValue('等等\n看看天气')
  await user.keyboard('{Meta>}{enter}{/Meta}')
  expect(await within(messages).findByText('你没选，直接回了')).toBeInTheDocument()
})

it('keeps an unfinished answer after closing the card and undoing an ignore', async () => {
  const { user, bridge, tail, messages } = await openTravelChat()
  await user.click(tail() ?? document.body)
  await user.type(answerBox(), '改成徒步{Escape}')
  await user.click(tail() ?? document.body)
  expect(answerBox()).toHaveValue('改成徒步')
  await user.click(screen.getByRole('button', { name: '忽略' }))
  const finish = Promise.withResolvers<void>()
  const ignoreAsk = bridge.ignoreAsk
  vi.spyOn(bridge, 'ignoreAsk').mockImplementationOnce(async (...args) => {
    await ignoreAsk(...args)
    await finish.promise
  })
  await user.click(await screen.findByRole('button', { name: '撤销' }))
  await within(messages).findByRole('button', { name: QUESTION })
  await act(async () => finish.resolve())
  expect(await screen.findByRole('textbox', { name: '写下你的回答…' })).toHaveValue('改成徒步')
})

it('offers a failed answer for another attempt on the same question', async () => {
  const { user, bridge, messages, tail } = await openTravelChat()
  vi.spyOn(bridge, 'send').mockRejectedValueOnce(new Error('连接中断'))
  await user.click(tail() ?? document.body)
  await user.type(answerBox(), '改到上午')
  await user.click(screen.getByRole('button', { name: '发送回答' }))
  await within(messages).findByText(/连接中断/)
  await user.click(tail() ?? document.body)
  expect(answerBox()).toHaveValue('改到上午')
  await user.click(screen.getByRole('button', { name: '发送回答' }))
  expect(await within(messages).findByText('你没选，直接回了')).toBeInTheDocument()
})

it.each(['typed', 'picked'])('restores the question and sidebar count when the %s answer is deleted', async (how) => {
  const { user, bridge, travel, messages, tail } = await openTravelChat()
  if (how === 'typed') {
    await user.type(screen.getByRole('textbox', { name: /说点什么/ }), '先不订{enter}')
  } else {
    await user.click(tail() ?? document.body)
    await user.click(screen.getByRole('button', { name: '先不订' }))
  }
  await within(messages).findByText(/收到，已记录/, undefined, { timeout: 3000 })
  expect(tail()).toBeNull()
  expect(within(travel).queryByText('等你决定 · 1 件')).not.toBeInTheDocument()
  const answer = (await bridge.history('travel')).findLast((entry) => entry.kind === 'user')
  if (!answer) throw new Error('Missing reply')
  await act(() => bridge.deleteMessages('travel', [answer.seq]))
  expect(within(messages).getByRole('button', { name: QUESTION })).toBeInTheDocument()
  expect(tail()).toBeInTheDocument()
  expect(within(travel).getByText('等你决定 · 1 件')).toBeInTheDocument()
})

it('opens the island on an ask from its line in the chat, and folds it away with Escape', async () => {
  const { user, messages } = await openTravelChat()
  await user.click(within(messages).getByRole('button', { name: QUESTION }))
  expect(screen.getByRole('button', { name: '忽略' })).toBeInTheDocument()
  await user.keyboard('{Escape}')
  expect(screen.queryByRole('button', { name: '忽略' })).not.toBeInTheDocument()
})

it('lets an ask go without answering it, and takes that back', async () => {
  const { user, messages, tail } = await openTravelChat()
  await user.click(tail() ?? document.body)
  await user.click(screen.getByRole('button', { name: '忽略' }))
  expect(await within(messages).findByText('你忽略了这件')).toBeInTheDocument()
  expect(tail()).toBeNull()
  await user.click(screen.getByRole('button', { name: '撤销' }))
  expect(await within(messages).findByRole('button', { name: QUESTION })).toBeInTheDocument()
  expect(screen.getByRole('button', { name: '先不订' })).toBeInTheDocument()
})

it('keeps the island question and badge while the user asks about another topic', async () => {
  const { user, travel, messages, tail } = await openTravelChat()
  await user.type(screen.getByRole('textbox', { name: /说点什么/ }), '明天几点开会？{enter}')
  await within(messages).findByText(/收到，已记录/, undefined, { timeout: 3000 })
  expect(within(messages).getByRole('button', { name: QUESTION })).toBeInTheDocument()
  expect(tail()).toBeInTheDocument()
  expect(within(travel).getByText('等你决定 · 1 件')).toBeInTheDocument()
})
