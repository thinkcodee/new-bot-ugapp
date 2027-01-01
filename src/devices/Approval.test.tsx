import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import type { MobileView } from '../../shared/mobile'
import { extraPermissions, type Permissions } from '../../shared/mobileSession'
import { Approval } from './Approval'

afterEach(cleanup)

const bots = Array.from({ length: 9 }, (_, index) => ({ id: 'bot' + index, name: 'Bot ' + index }))
const phone = { id: 'paired', phone: 'Phone', isOnline: false, botIds: ['bot0', 'bot2'] }
const all: Permissions = ['read', 'send', 'stopReply', 'stopTask', 'decide', 'handoff', ...extraPermissions]
const request = {
  id: 'pair',
  phone: 'Phone',
  canBatch: true,
  canChoose: true,
  canHandoff: true,
  canWork: true,
  recipient: 'example.org',
}
const button = (name: string | RegExp) => screen.getByRole('button', { name })
const check = (name: string | RegExp) => screen.getByRole('checkbox', { name })

function setup(options: Partial<NonNullable<MobileView['pending']>> = {}, permissions?: Permissions) {
  const user = userEvent.setup()
  const answer = vi.fn()
  const props = {
    request: { ...request, ...options },
    bots,
    roster: [],
    target: permissions && { ...phone, permissions },
    onAnswer: answer,
  }
  const { rerender } = render(<Approval {...props} />)
  const enter = (code = '123456') => user.type(screen.getByLabelText('手机上的 6 位核对码'), code)
  return { user, answer, enter, props, rerender }
}

it('separates choosing bots and granting permissions at approval', async () => {
  const { user, answer, enter } = setup()
  expect(screen.getByRole('button', { name: '选择 Bot · 0', pressed: true })).toBeVisible()
  expect(screen.getByRole('button', { name: '权限 · 0', pressed: false })).toBeVisible()
  expect(button('允许查看')).toBeDisabled()
  await enter('123 45a67')
  expect(button('允许查看')).toBeDisabled()
  await user.click(check('Bot 0'))
  await user.click(button('权限 · 0'))
  expect(check(/发给电脑主模型/)).toBeDisabled()
  expect(check(/接受手机委托/)).toBeDisabled()
  await user.click(check(/查看近期对话/))
  await user.click(check(/发给电脑主模型/))
  expect(check(/接受手机委托/)).not.toBeChecked()
  await user.click(check(/接受手机委托/))
  await user.click(check(/查看近期对话/))
  expect(check(/发给电脑主模型/)).not.toBeChecked()
  await user.click(button('允许查看'))
  expect(answer).toHaveBeenCalledExactlyOnceWith({ code: '123456', botIds: ['bot0'] })
})

it('blocks legacy clients above eight readable bots but allows all names', async () => {
  const { user, enter, answer } = setup({ canBatch: false })
  await enter()
  await user.click(button('全选 Bot'))
  expect(button('允许查看')).toBeEnabled()
  await user.click(button('权限 · 0'))
  await user.click(check(/查看近期对话/))
  expect(button('允许所选操作')).toBeDisabled()
  expect(button('允许所选操作')).toHaveAccessibleDescription(/已选 9 个 Bot.*最多.*8 个.*取消勾选 1 个/)
  await user.click(button('选择 Bot · 9'))
  await user.click(check('Bot 0'))
  expect(button('允许所选操作')).toBeEnabled()
  await user.click(button('允许所选操作'))
  expect(answer).toHaveBeenCalledWith({
    code: '123456',
    botIds: bots.slice(1).map((bot) => bot.id),
    permissions: ['read'],
  })
})

it('submits names only for an older client without actions', async () => {
  const { user, enter, answer } = setup({ canChoose: false })
  await user.click(button('全选 Bot'))
  expect(screen.getAllByRole('checkbox', { checked: true })).toHaveLength(9)
  await user.click(button('取消全选'))
  expect(screen.queryAllByRole('checkbox', { checked: true })).toHaveLength(0)
  await user.click(button('全选 Bot'))
  await user.click(button('权限 · 0'))
  expect(screen.queryByRole('checkbox')).toBeNull()
  await enter()
  await user.click(button('允许查看'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: bots.map((bot) => bot.id) })
})

it('selects all available local permissions independently of bots, excluding model-dependent choices', async () => {
  const { user, enter, answer } = setup({ canWork: false, recipient: null })
  await user.click(check('Bot 1'))
  await user.click(button('权限 · 0'))
  await user.click(button('全选权限'))
  expect(check(/发给电脑主模型/)).not.toBeChecked()
  expect(check(/接受手机委托/)).not.toBeChecked()
  await user.click(button('取消全选'))
  expect(button('选择 Bot · 1')).toBeVisible()
  await user.click(button('全选权限'))
  await user.click(check('停止回复'))
  await enter()
  expect(answer).not.toHaveBeenCalled()
  await user.click(button('允许所选操作'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: ['bot1'], permissions: ['read', 'stopTask', 'decide'] })
})

it('allows all fourteen ordinary actions for a current client but never grants execution', async () => {
  const { user, enter, answer } = setup()
  await user.click(button('全选 Bot'))
  await user.click(button('权限 · 0'))
  expect(screen.getByText(/example.org/)).toBeVisible()
  await user.click(button('全选权限'))
  expect(screen.getAllByRole('checkbox', { checked: true })).toHaveLength(14)
  expect(button('允许所选操作')).toBeDisabled()
  await user.click(button('选择 Bot · 9'))
  expect(screen.getByText('example.org')).toBeVisible()
  await enter()
  expect(answer).not.toHaveBeenCalled()
  await user.click(button('允许所选操作'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: bots.map((bot) => bot.id), permissions: all })
})

it('limits remote choices to the local grant and current client and model', async () => {
  const { user, enter, answer } = setup({ canHandoff: false, canWork: false, recipient: null }, [
    'read',
    'send',
    'handoff',
    'materials',
  ])
  expect(screen.getAllByRole('checkbox')).toHaveLength(2)
  expect(screen.queryByRole('checkbox', { name: 'Bot 1' })).toBeNull()
  await user.click(check('Bot 2'))
  await user.click(button('权限 · 0'))
  expect(screen.getAllByRole('checkbox')).toHaveLength(2)
  await user.click(button('全选权限'))
  expect(check(/发给电脑主模型/)).toBeDisabled()
  await enter()
  await user.click(button('允许远程访问'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: ['bot2'], permissions: ['read'] })
})

it('does not copy a previous grant or include execution for remote pairing', async () => {
  const { user, enter, answer } = setup({}, [...all, 'execute'])
  expect(screen.queryByRole('checkbox', { checked: true })).toBeNull()
  await user.click(button('全选 Bot'))
  await user.click(button('权限 · 0'))
  await user.click(button('全选权限'))
  await enter()
  await user.click(button('允许远程访问'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: phone.botIds, permissions: all })
})

it('drops choices that leave the local scope during a remote request', async () => {
  const { user, enter, answer, props, rerender } = setup({}, all)
  await user.click(button('全选 Bot'))
  await user.click(button('权限 · 0'))
  await user.click(button('全选权限'))
  await enter()
  rerender(<Approval {...props} target={{ ...phone, botIds: ['bot2'] }} />)
  expect(screen.queryByRole('checkbox')).toBeNull()
  expect(screen.queryByRole('button', { name: '全选权限' })).toBeNull()
  await user.click(button('允许远程访问'))
  expect(answer).toHaveBeenCalledWith({ code: '123456', botIds: ['bot2'] })
})

it('does not allow another approval or denial while a decision is pending', async () => {
  const { user, enter, answer, props, rerender } = setup()
  await user.click(button('全选 Bot'))
  await enter()
  rerender(<Approval {...props} isBusy />)
  expect(button('允许查看')).toBeDisabled()
  expect(button('拒绝')).toBeDisabled()
  rerender(<Approval {...props} />)
  await user.click(button('拒绝'))
  expect(answer).toHaveBeenCalledExactlyOnceWith(null)
})
