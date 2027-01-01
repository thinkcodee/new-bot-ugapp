import { cleanup, render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import { setLanguage } from '../../shared/language'
import type { MobileView } from '../../shared/mobile'
import { extraPermissions, type Permissions } from '../../shared/mobileSession'
import { PhoneAccess } from './PhoneAccess'

afterEach(() => {
  cleanup()
  setLanguage('zh')
})

const bots = Array.from({ length: 201 }, (_, index) => ({ id: 'bot' + index, name: 'Bot ' + index }))
const all: Permissions = ['read', 'send', 'stopReply', 'stopTask', 'decide', 'handoff', ...extraPermissions]
const phone: MobileView['phones'][number] = {
  id: 'phone',
  phone: 'Phone',
  botIds: bots.map((bot) => bot.id),
  permissions: ['read', 'send'],
  isOnline: true,
  remote: {
    id: 'remote',
    isOnline: false,
    isEnabled: false,
    isAvailable: false,
    botIds: ['bot0', 'bot2'],
    permissions: ['read', 'send'],
  },
}
const button = (name: string | RegExp) => screen.getByRole('button', { name })
const check = (name: string | RegExp) => screen.getByRole('checkbox', { name })
function setup(route: 'local' | 'remote' = 'local', permissions = phone.permissions, isOn = true) {
  const user = userEvent.setup()
  const bridge = {
    answer: vi.fn(),
    read: vi.fn(),
    setEnabled: vi.fn(),
    cancel: vi.fn(),
    invite: vi.fn(),
    inviteRemote: vi.fn(),
    grantRemotePermissions: vi.fn(async () => {}),
    grantExecution: vi.fn(async () => {}),
    setRemoteEnabled: vi.fn(),
    restrict: vi.fn(async () => {}),
    revoke: vi.fn(async () => {}),
    subscribe: () => () => {},
  }
  const props = {
    phone: { ...phone, permissions },
    route,
    bots,
    roster: [],
    bridge,
    isOn,
    onSetup: vi.fn(),
    onCommit: (action: () => Promise<void>) => action(),
    onBack: vi.fn(),
  }
  const { rerender } = render(<PhoneAccess {...props} />)
  async function confirm(name = '确认收回') {
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
  }
  return { user, bridge, confirm, props, rerender }
}

it('requires a confirmation before withdrawing read access and all dependent permissions', async () => {
  const { user, bridge, confirm } = setup('local', ['read', 'send', 'execute'])
  await user.click(check('查看近期对话、任务与问题'))
  expect(bridge.restrict).not.toHaveBeenCalled()
  expect(screen.getByRole('dialog')).toHaveTextContent(/所有权限.*远程/)
  await confirm()
  expect(bridge.restrict).toHaveBeenCalledWith('phone', [])
})

it('opens a large local grant as a read-only bot list only on demand', async () => {
  const { user } = setup()
  expect(screen.getByText('201 个 Bot · 2 项权限')).toBeVisible()
  expect(screen.queryByText('Bot 200')).toBeNull()
  await user.click(button('已分享的 Bot · 201'))
  expect(screen.getAllByRole('listitem')).toHaveLength(201)
  expect(screen.getByText('Bot 200')).toBeVisible()
  expect(screen.queryByRole('checkbox')).toBeNull()
})

it('warns about command and model access and grants execution only for the current local scope', async () => {
  const { user, bridge, confirm } = setup()
  await user.click(button('开启…'))
  const dialog = screen.getByRole('dialog')
  expect(dialog).toHaveTextContent(/Phone.*局域网.*201 个 Bot/)
  expect(dialog).toHaveTextContent(/命令.*文件.*联网.*其他 Bot.*模型.*费用/)
  expect(bridge.grantExecution).not.toHaveBeenCalled()
  await confirm('确认开启')
  expect(bridge.grantExecution).toHaveBeenCalledExactlyOnceWith(phone.id, phone.botIds)
})

it('prevents granting an altered scope against the previous confirmation', async () => {
  const { user, props, rerender, bridge } = setup()
  await user.click(button('开启…'))
  rerender(<PhoneAccess {...props} phone={{ ...phone, botIds: ['bot2'] }} />)
  expect(screen.queryByRole('dialog')).toBeNull()
  expect(bridge.grantExecution).not.toHaveBeenCalled()
})

it('can revoke execution alone or while removing send access', async () => {
  const { user, bridge, confirm } = setup('local', ['read', 'send', 'execute'])
  expect(button('权限 · 2')).toBeVisible()
  await user.click(button('关闭…'))
  await confirm('确认关闭')
  expect(bridge.restrict).toHaveBeenCalledWith('phone', ['read', 'send'])
  await user.click(check(/发送消息/))
  expect(screen.getByRole('dialog')).toHaveTextContent(/电脑执行/)
  await confirm()
  expect(bridge.restrict).toHaveBeenLastCalledWith('phone', ['read'])
})

it('keeps remote execution unavailable until enabled locally', () => {
  setup('remote')
  expect(screen.getByText(/先在局域网开启/)).toBeVisible()
  expect(screen.queryByRole('button', { name: '开启…' })).toBeNull()
})

it('copies ordinary permissions only and confirms execution separately for the remote bots', async () => {
  const { user, bridge, confirm } = setup('remote', [...all, 'execute'])
  await user.click(button(/使用全部局域网权限/))
  const copy = screen.getByRole('dialog')
  expect(copy).toHaveTextContent(/Phone.*14 项.*2 个 Bot.*电脑执行/)
  expect(copy).toHaveTextContent(/历史.*资料库.*任务/)
  expect(bridge.grantRemotePermissions).not.toHaveBeenCalled()
  await confirm('确认授权')
  expect(bridge.grantRemotePermissions).toHaveBeenCalledWith('remote', all)
  expect(bridge.grantExecution).not.toHaveBeenCalled()
  await user.click(button('开启…'))
  expect(screen.getByRole('dialog')).toHaveTextContent(/Phone.*Tailscale.*2 个 Bot/)
  await confirm('确认开启')
  expect(bridge.grantExecution).toHaveBeenCalledExactlyOnceWith('remote', ['bot0', 'bot2'])
})

it('can cancel copying a partial grant in English', async () => {
  setLanguage('en')
  const { user, bridge, confirm } = setup('remote', all)
  await user.click(button(/Use all local permissions/))
  expect(screen.getByRole('dialog')).toHaveTextContent('14 permissions')
  await confirm('Cancel')
  expect(bridge.grantRemotePermissions).not.toHaveBeenCalled()
})

it('restricts remote bots and permissions without changing the LAN grant', async () => {
  const { user, bridge, confirm } = setup('remote')
  expect(screen.queryByRole('button', { name: /使用全部局域网权限/ })).toBeNull()
  await user.click(button('已分享的 Bot · 2'))
  await user.click(check('Bot 0'))
  expect(bridge.restrict).not.toHaveBeenCalled()
  await confirm()
  expect(bridge.restrict).toHaveBeenCalledWith('remote', ['read', 'send'], ['bot2'])
  await user.click(button('权限 · 2'))
  await user.click(check(/查看近期对话/))
  await confirm()
  expect(bridge.restrict).toHaveBeenLastCalledWith('remote', [])
})

it('keeps the last remote bot and allows revocation with connections off', async () => {
  const { user, bridge, confirm, props, rerender } = setup('remote', [], false)
  if (!phone.remote) throw new Error('Missing remote fixture')
  rerender(
    <PhoneAccess
      {...props}
      phone={{ ...props.phone, remote: { ...phone.remote, botIds: ['bot2'], permissions: [] } }}
    />,
  )
  expect(screen.queryByRole('button', { name: /重新授权/ })).toBeNull()
  expect(screen.queryByRole('button', { name: /使用全部局域网权限/ })).toBeNull()
  await user.click(button('已分享的 Bot · 1'))
  expect(check('Bot 2')).toBeDisabled()
  await user.click(button(/撤销远程授权/))
  expect(bridge.revoke).not.toHaveBeenCalled()
  expect(screen.getByRole('dialog')).toHaveTextContent(/局域网/)
  await confirm('撤销远程授权')
  expect(bridge.revoke).toHaveBeenCalledExactlyOnceWith('remote')
})
