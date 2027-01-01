import { cleanup, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import { MAIN_BOT_ID, secretary } from '../../shared/bot'
import type { OnboardingChoices } from '../../shared/bridge'
import type { ModelServicesView } from '../../shared/modelServices'
import type { SidebarState } from '../../shared/sidebar'
import { INITIAL_SIDEBAR } from '../sidebar/sidebarState'
import { UgnasMobileSetup } from './UgnasMobileSetup'

afterEach(cleanup)

const NO_SERVICES: ModelServicesView = { accounts: [], chat: null, searchProvider: null, tavily: null }
const CONNECTED: ModelServicesView = {
  accounts: [
    {
      id: 'deepseek',
      service: 'deepseek',
      name: 'DeepSeek',
      baseURL: 'https://api.deepseek.com',
      keyHint: '••••1234',
    },
  ],
  chat: { accountId: 'deepseek', model: 'deepseek-flash' },
  searchProvider: null,
  tavily: null,
}

/** 引导页要的那些方法：模型服务、引导和侧边栏。 */
type SetupBridge = Parameters<typeof UgnasMobileSetup>[0]['bridge']

/** 一个 UGOS 后端：记录它收到的调用，按脚本回答。 */
function ugosBridge(overrides: Partial<SetupBridge> = {}) {
  const calls: { onboard?: OnboardingChoices; saveAccount?: unknown; setChatModel?: unknown } = {}
  const bridge: SetupBridge = {
    getModelServices: vi.fn(async () => NO_SERVICES),
    listModels: vi.fn(async () => ['deepseek-flash', 'deepseek-pro']),
    saveAccount: vi.fn(async (input) => {
      calls.saveAccount = input
      return CONNECTED
    }),
    setChatModel: vi.fn(async (choice) => {
      calls.setChatModel = choice
      return { ...CONNECTED, chat: choice }
    }),
    onboard: vi.fn(async (choices: OnboardingChoices) => {
      calls.onboard = choices
      return [secretary()]
    }),
    getSidebar: vi.fn(async () => null),
    saveSidebar: vi.fn(async () => []),
    ...overrides,
  }
  return { calls, bridge }
}

/** 已经有模型服务的后端：引导从第二步开始。 */
function connectedBridge(overrides: Partial<SetupBridge> = {}) {
  return ugosBridge({ getModelServices: vi.fn(async () => CONNECTED), ...overrides })
}

it('connects a model service from the phone window itself, without a desktop browser', async () => {
  const { bridge } = ugosBridge()
  render(<UgnasMobileSetup bridge={bridge} onDone={() => {}} />)

  await waitFor(() => expect(screen.getByLabelText('API Key')).toBeInTheDocument())
  await userEvent.type(screen.getByLabelText('API Key'), 'sk-test-key')
  await userEvent.click(screen.getByRole('button', { name: '连接' }))

  await waitFor(() => expect(screen.getByRole('button', { name: '下一步' })).toBeInTheDocument())
  expect(screen.getAllByText('deepseek-flash').length).toBeGreaterThan(0)
})

it('names the assistant and hires a team, then reports it is done', async () => {
  const done = vi.fn()
  const { bridge, calls } = connectedBridge()
  render(<UgnasMobileSetup bridge={bridge} onDone={done} />)

  await waitFor(() => expect(screen.getByRole('button', { name: '下一步' })).toBeInTheDocument())
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))

  await userEvent.type(screen.getByLabelText('主助手的名字'), '小绿')
  await userEvent.type(screen.getByLabelText('它该怎么称呼你'), '老板')
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))

  await userEvent.click(screen.getByRole('button', { name: '程序员' }))
  await userEvent.click(screen.getByRole('button', { name: '开始聊天' }))

  await waitFor(() => expect(done).toHaveBeenCalled())
  expect(calls.onboard?.bossName).toBe('小绿')
  expect(calls.onboard?.address).toBe('老板')
  expect(calls.onboard?.hires.length).toBeGreaterThan(0)
})

it('lets the user skip hiring a team and still finish', async () => {
  const done = vi.fn()
  const { bridge, calls } = connectedBridge()
  render(<UgnasMobileSetup bridge={bridge} onDone={done} />)

  await waitFor(() => expect(screen.getByRole('button', { name: '下一步' })).toBeInTheDocument())
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))
  await userEvent.click(screen.getByRole('button', { name: '先不雇团队' }))

  await waitFor(() => expect(done).toHaveBeenCalled())
  expect(calls.onboard?.hires).toEqual([])
})

it('saves the hired bots into the sidebar the computer reads', async () => {
  const done = vi.fn()
  const saveSidebar = vi.fn(async (_next: SidebarState) => [])
  const { bridge } = connectedBridge({ saveSidebar })
  render(<UgnasMobileSetup bridge={bridge} onDone={done} />)

  await waitFor(() => expect(screen.getByRole('button', { name: '下一步' })).toBeInTheDocument())
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))
  await userEvent.click(screen.getByRole('button', { name: '下一步' }))
  await userEvent.click(screen.getByRole('button', { name: '先不雇团队' }))

  await waitFor(() => expect(done).toHaveBeenCalled())
  const saved = saveSidebar.mock.calls.at(-1)?.[0]
  expect(saved?.bots.some((bot) => bot.id === MAIN_BOT_ID)).toBe(true)
  expect(saved?.pinned).toContain(secretary().id)
  expect(saved?.bots.length).toBeGreaterThan(INITIAL_SIDEBAR.bots.length)
})

it('says why the model service could not be reached', async () => {
  const { bridge } = ugosBridge({
    getModelServices: vi.fn(async () => {
      throw new Error('UGOS backend unreachable')
    }),
  })
  render(<UgnasMobileSetup bridge={bridge} onDone={() => {}} />)

  await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('UGOS backend unreachable'))
})
