import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import type { MobileBridge, MobileView } from '../../shared/mobile'
import { DeviceEntry } from './DeviceEntry'

afterEach(cleanup)

const iphone: MobileView['phones'][number] = {
  id: 'first',
  phone: 'iPhone',
  isOnline: false,
  botIds: ['one'],
  permissions: ['read'],
}
const pixel = { id: 'second', phone: 'Pixel', isOnline: false, botIds: ['two'] }
const remote = { id: 'remote', botIds: ['one'], isEnabled: true, isAvailable: true, isOnline: false }
const invitation = 'NB1 192.168.1.2 local invitation'
const pending = { id: 'request', phone: 'Pixel', canChoose: true }
const idle = { pending: null, invitation: null, expiresAt: undefined, tailscale: undefined }
const initial: MobileView = {
  isOn: true,
  phones: [iphone],
  bots: [
    { id: 'one', name: 'Alpha' },
    { id: 'two', name: 'Beta' },
  ],
  ...idle,
}
const button = (name: string | RegExp) => screen.getByRole('button', { name })
const entry = () => button(/^设备 · /)
const dialog = () => screen.getByRole('dialog', { name: '设备' })
const qr = () => screen.getByRole('img', { name: '手机 App 一次性邀请二维码' })

function setup(options: Partial<MobileView> = {}) {
  const user = userEvent.setup()
  let view = { ...initial, ...options }
  const listeners = new Set<(value: MobileView) => void>()
  function publish(patch: Partial<MobileView>) {
    view = { ...view, ...patch }
    for (const listener of listeners) listener(view)
  }
  const bridge = {
    read: vi.fn(async () => view),
    subscribe: vi.fn<MobileBridge['subscribe']>((listener) => {
      listeners.add(listener)
      return () => listeners.delete(listener)
    }),
    setEnabled: vi.fn(async (isOn: boolean) => publish({ isOn })),
    invite: vi.fn(async () => publish({ invitation, expiresAt: Date.now() + 120_000 })),
    cancel: vi.fn(async () => publish(idle)),
    answer: vi.fn<MobileBridge['answer']>(async () => publish(idle)),
    inviteRemote: vi.fn<MobileBridge['inviteRemote']>(),
    setRemoteEnabled: vi.fn<MobileBridge['setRemoteEnabled']>(),
    restrict: vi.fn<MobileBridge['restrict']>(),
    revoke: vi.fn<MobileBridge['revoke']>(),
    grantExecution: vi.fn(),
    grantRemotePermissions: vi.fn(),
  } satisfies MobileBridge
  const mount = () => render(<DeviceEntry bridge={bridge} roster={[]} />)
  const { unmount } = mount()
  const emit = (patch: Partial<MobileView>) => act(() => publish(patch))
  const open = () => user.click(entry())
  async function confirm(title: string, label: string) {
    const prompt = screen.getByRole('dialog', { name: title })
    await user.click(within(prompt).getByRole('button', { name: label }))
    await waitFor(() => expect(prompt).not.toBeInTheDocument())
  }
  async function approve(label = '允许查看') {
    await user.type(screen.getByLabelText('手机上的 6 位核对码'), '123456')
    await user.click(screen.getByRole('checkbox', { name: 'Beta' }))
    await user.click(button(label))
  }
  return { user, bridge, mount, unmount, listeners, emit, publish, open, confirm, approve }
}

it('tracks connection events while closed without a read and releases the subscription on unmount', async () => {
  const { user, bridge, mount, unmount, listeners, emit, open } = setup()
  emit({ phones: [{ ...iphone, remote }] })
  expect(entry()).toHaveAccessibleName('设备 · 已配对 1 台 · 全部离线')
  expect(bridge.read).not.toHaveBeenCalled()
  unmount()
  expect(listeners.size).toBe(0)
  mount()
  expect(bridge.subscribe).toHaveBeenCalledTimes(2)
  emit({ phones: [{ ...iphone, isOnline: true }] })
  expect(entry()).toHaveAccessibleName('设备 · iPhone · 局域网在线')
  expect(bridge.read).not.toHaveBeenCalled()
  await open()
  await user.click(button('关闭设备窗口'))
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
  emit({ phones: [] })
  expect(entry()).toHaveAccessibleName('设备 · 尚未配对手机')
  expect(bridge.read).toHaveBeenCalledOnce()
  await open()
  expect(button('已安装，去配对')).toBeInTheDocument()
  expect(bridge.read).toHaveBeenCalledTimes(2)
  expect(listeners.size).toBe(1)
})

it('keeps a newer subscription event over a late read in both the rail and the dialog', async () => {
  const { bridge, emit, open } = setup()
  const read = Promise.withResolvers<MobileView>()
  bridge.read.mockReturnValueOnce(read.promise)
  await open()
  expect(dialog()).toHaveTextContent('正在读取设备')
  emit({ phones: [{ ...pixel, isOnline: true }] })
  await act(async () => read.resolve(initial))
  expect(entry()).toHaveAccessibleName('设备 · Pixel · 局域网在线')
  expect(screen.getByRole('heading', { name: 'Pixel' })).toBeInTheDocument()
})

it('counts each connected phone once even if both routes are active', async () => {
  const { emit, open } = setup()
  await open()
  emit({
    phones: [
      { ...iphone, isOnline: true, remote: { ...remote, isOnline: true } },
      { ...pixel, isOnline: true },
      { ...iphone, id: 'third', phone: 'Android' },
    ],
  })
  expect(entry()).toHaveAccessibleName('设备 · 2 台在线 · 1 台远程')
  expect(dialog()).toHaveTextContent('2 / 3 在线')
  expect(button(/iPhone.*远程在线/)).toHaveAttribute('aria-current', 'true')
  expect(button(/Pixel.*局域网在线/)).toBeInTheDocument()
  expect(button(/Android.*离线/)).toBeInTheDocument()
  emit({ phones: [{ ...iphone, remote: { ...remote, isOnline: true } }] })
  expect(entry()).toHaveAccessibleName('设备 · iPhone · 远程在线')
  emit({ phones: [{ ...iphone, remote: { ...remote, isOnline: true, isEnabled: false } }] })
  expect(dialog()).toHaveTextContent('0 / 1 在线')
  expect(entry()).toHaveAccessibleName(/全部离线/)
})

it('recovers from a read error without changing the connection settings', async () => {
  const { user, bridge, open } = setup()
  bridge.read.mockRejectedValueOnce(new Error('Read failed'))
  await open()
  expect(screen.getByRole('alert')).toHaveTextContent('Read failed')
  await user.click(button('重试'))
  expect(button(/iPhone.*离线/)).toBeInTheDocument()
  expect(bridge.setEnabled).not.toHaveBeenCalled()
})

it('confirms how many phones will disconnect and preserves the pairs when enabling again', async () => {
  const { user, bridge, open, confirm, emit } = setup({ phones: [{ ...iphone, isOnline: true }, pixel] })
  await open()
  const toggle = () => user.click(screen.getByRole('switch', { name: '允许手机连接' }))
  await toggle()
  expect(screen.getByRole('dialog', { name: '关闭手机连接？' })).toHaveTextContent(/1 台.*保留现有配对和权限/)
  await confirm('关闭手机连接？', '取消')
  expect(bridge.setEnabled).not.toHaveBeenCalled()
  await toggle()
  await confirm('关闭手机连接？', '关闭连接')
  expect(bridge.setEnabled).toHaveBeenCalledExactlyOnceWith(false)
  expect(entry()).toHaveAccessibleName('设备 · 手机连接已关闭')
  expect(button(/iPhone.*连接已关闭/)).toBeInTheDocument()
  expect(dialog()).toHaveTextContent('0 / 2 在线')
  expect(screen.queryByRole('button', { name: '配对手机' })).toBeNull()
  emit({ phones: [iphone, pixel] })
  await toggle()
  expect(bridge.setEnabled).toHaveBeenLastCalledWith(true)
  expect(entry()).toHaveAccessibleName('设备 · 已配对 2 台 · 全部离线')
  expect(bridge.invite).not.toHaveBeenCalled()
  expect(bridge.revoke).not.toHaveBeenCalled()
})

it('generates the first invitation only after explicitly enabling access', async () => {
  const { user, bridge, open } = setup({ isOn: false, phones: [] })
  await open()
  await user.click(button('已安装，去配对'))
  expect(bridge.setEnabled).not.toHaveBeenCalled()
  expect(bridge.invite).not.toHaveBeenCalled()
  await user.click(button('开启并生成邀请'))
  expect(bridge.setEnabled).toHaveBeenCalledExactlyOnceWith(true)
  expect(bridge.setEnabled).toHaveBeenCalledBefore(bridge.invite)
  expect(qr()).toBeInTheDocument()
  expect(dialog()).toHaveTextContent(/一次性邀请 · \d:\d\d 后过期/)
})

it('keeps the same invite in manual and QR modes until leaving the pairing step or closing the dialog', async () => {
  const { user, bridge, open } = setup({ phones: [] })
  await open()
  await user.click(button('已安装，去配对'))
  await user.click(button('手动输入邀请'))
  expect(screen.getByText(invitation)).toBeInTheDocument()
  await user.click(button('显示二维码'))
  expect(qr()).toBeInTheDocument()
  expect(bridge.cancel).not.toHaveBeenCalled()
  await user.click(button('返回下载页'))
  expect(bridge.cancel).toHaveBeenCalledOnce()
  await user.click(button('已安装，去配对'))
  expect(bridge.invite).toHaveBeenCalledTimes(2)
  await user.click(button('关闭设备窗口'))
  expect(bridge.cancel).toHaveBeenCalledTimes(2)
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
})

it('keeps an existing LAN invite until cancellation and stays open when cancellation fails', async () => {
  const { user, bridge, open } = setup({ invitation })
  await open()
  expect(qr()).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: '设置远程访问' })).toBeNull()
  expect(bridge.cancel).not.toHaveBeenCalled()
  bridge.cancel.mockRejectedValueOnce(new Error('Cancel failed'))
  await user.click(button('我的设备'))
  expect(screen.getByRole('alert')).toHaveTextContent('Cancel failed')
  expect(qr()).toBeInTheDocument()
  await user.click(button('我的设备'))
  expect(button(/iPhone.*离线/)).toBeInTheDocument()
  expect(bridge.inviteRemote).not.toHaveBeenCalled()
})

it('warns before disabling the first pairing and cancels the pending request when the modal is dismissed', async () => {
  const { user, bridge, open, confirm } = setup({ phones: [], pending })
  await open()
  await user.click(screen.getByRole('switch', { name: '允许手机连接' }))
  expect(screen.getByRole('dialog', { name: '关闭手机连接？' })).toHaveTextContent('当前配对请求将取消')
  await confirm('关闭手机连接？', '取消')
  expect(bridge.setEnabled).not.toHaveBeenCalled()
  expect(bridge.cancel).not.toHaveBeenCalled()
  fireEvent(dialog(), new Event('cancel', { cancelable: true }))
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
  expect(bridge.cancel).toHaveBeenCalledOnce()
  expect(bridge.answer).not.toHaveBeenCalled()
})

it('removes the expired invite and offers to issue a new one', async () => {
  const { user, bridge, open, emit } = setup({ phones: [], invitation })
  await open()
  emit(idle)
  expect(screen.getByText('邀请已过期')).toBeInTheDocument()
  expect(screen.queryByRole('img', { name: '手机 App 一次性邀请二维码' })).toBeNull()
  expect(screen.queryByRole('button', { name: '复制邀请' })).toBeNull()
  await user.click(button('重新邀请'))
  expect(bridge.invite).toHaveBeenCalledOnce()
  expect(qr()).toBeInTheDocument()
})

it('requires a new code after a failed pairing attempt', async () => {
  const { user, bridge, open, emit, publish, approve } = setup({ phones: [], pending })
  await open()
  bridge.answer.mockImplementationOnce(async () => {
    publish(idle)
    throw new Error('核对码或授权范围不符，已拒绝连接。')
  })
  await approve()
  expect(screen.getByRole('heading', { name: '配对未完成' })).toBeInTheDocument()
  expect(screen.getByRole('alert')).toHaveTextContent(/核对码或授权范围不符/)
  await user.click(button('重新邀请'))
  emit({ invitation: null, pending: { ...pending, id: 'another' } })
  expect(screen.getByLabelText('手机上的 6 位核对码')).toHaveValue('')
  expect(button('允许查看')).toBeDisabled()
})

it('rejects a pending phone without creating a pair', async () => {
  const { user, bridge, open } = setup({ phones: [], pending })
  await open()
  await user.click(button('拒绝'))
  expect(bridge.answer).toHaveBeenCalledExactlyOnceWith(pending.id, null)
  expect(entry()).toHaveAccessibleName('设备 · 尚未配对手机')
  expect(button('已安装，去配对')).toBeInTheDocument()
})

it('pairs an additional phone directly and waits for its own live session before marking it online', async () => {
  const { user, bridge, open, emit, publish, approve } = setup()
  await open()
  await user.click(button('配对手机'))
  expect(bridge.invite).toHaveBeenCalledOnce()
  expect(qr()).toBeInTheDocument()
  emit({ invitation: null, pending })
  bridge.answer.mockImplementationOnce(async () => publish({ ...idle, phones: [iphone, pixel] }))
  await approve()
  expect(bridge.answer).toHaveBeenCalledExactlyOnceWith(pending.id, { code: '123456', botIds: ['two'] })
  expect(button(/Pixel.*离线/)).toHaveAttribute('aria-current', 'true')
  expect(entry()).toHaveAccessibleName('设备 · 已配对 2 台 · 全部离线')
  emit({ phones: [iphone, { ...pixel, isOnline: true }] })
  expect(entry()).toHaveAccessibleName('设备 · Pixel · 局域网在线')
  expect(dialog()).toHaveTextContent('1 / 2 在线')
})

it.each([
  { target: iphone, warning: /立即断开/ },
  { target: { ...iphone, remote }, warning: /局域网和远程授权将同时撤销/ },
])('confirms revocation of the selected offline phone with the warning $warning', async ({ target, warning }) => {
  const { user, bridge, open, publish, confirm, emit } = setup({ phones: [pixel, target] })
  await open()
  await user.click(button(/iPhone.*离线/))
  emit({ phones: [{ ...pixel, isOnline: true }, target] })
  expect(button(/iPhone.*离线/)).toHaveAttribute('aria-current', 'true')
  await user.click(button('iPhone 的更多操作'))
  await user.click(screen.getByRole('menuitem', { name: '撤销手机授权…' }))
  expect(bridge.revoke).not.toHaveBeenCalled()
  const title = '撤销「iPhone」的授权？'
  expect(screen.getByRole('dialog', { name: title })).toHaveTextContent(warning)
  bridge.revoke.mockImplementationOnce(async () => publish({ phones: [pixel] }))
  await confirm(title, '撤销授权')
  expect(bridge.revoke).toHaveBeenCalledExactlyOnceWith(iphone.id)
  expect(button(/Pixel.*离线/)).toHaveAttribute('aria-current', 'true')
})

it('distinguishes identically named phones in the list and the confirmation without changing their IDs', async () => {
  const other = { ...iphone, id: 'second-3456' }
  const { user, bridge, open, confirm, emit } = setup({ phones: [{ ...iphone, id: 'first-1234' }, other] })
  await open()
  expect(button(/^iPhone · 1234.*离线/)).toHaveAttribute('aria-current', 'true')
  await user.click(button(/^iPhone · 3456.*离线/))
  emit({
    phones: [
      { ...iphone, id: 'first-1234' },
      { ...other, isOnline: true },
    ],
  })
  expect(entry()).toHaveAccessibleName('设备 · iPhone · 3456 · 局域网在线')
  await user.click(button('iPhone · 3456 的更多操作'))
  await user.click(screen.getByRole('menuitem', { name: '撤销手机授权…' }))
  await confirm('撤销「iPhone · 3456」的授权？', '撤销授权')
  expect(bridge.revoke).toHaveBeenCalledExactlyOnceWith(other.id)
})

it('keeps the grant open throughout a delayed restriction and shows its original state on failure', async () => {
  const { user, bridge, open, confirm } = setup({ phones: [iphone, pixel] })
  const saving = Promise.withResolvers<void>()
  bridge.restrict.mockReturnValueOnce(saving.promise)
  await open()
  await user.click(button(/^局域网权限/))
  const read = () => screen.getByRole('checkbox', { name: /查看近期对话/ })
  await user.click(read())
  await confirm('收回这项权限？', '确认收回')
  expect(bridge.restrict).toHaveBeenCalledExactlyOnceWith(iphone.id, [])
  expect(button('关闭设备窗口')).toBeDisabled()
  fireEvent(dialog(), new Event('cancel', { cancelable: true }))
  await user.click(button(/Pixel.*离线/))
  expect(read()).toBeChecked()
  await act(async () => saving.reject(new Error('Denied')))
  expect(screen.getByRole('alert')).toHaveTextContent('Denied')
  expect(read()).toBeChecked()
  expect(button('关闭设备窗口')).toBeEnabled()
})

const tailscale = { phoneId: pixel.id, host: '100.91.22.17', pin: 'Y'.repeat(43) }
const remoteInvitation = ['NBT1', tailscale.host, tailscale.pin, 'a'.repeat(22)].join(' ')

it('invites only the selected phone over Tailscale and exposes its complete Mac identity after a retry', async () => {
  const { user, bridge, open, publish } = setup({ phones: [iphone, pixel] })
  await open()
  await user.click(button(/Pixel.*离线/))
  await user.click(button('设置远程访问'))
  expect(dialog()).toHaveTextContent(/Pixel.*同一 Wi-Fi/)
  expect(screen.getByRole('link', { name: '下载 Tailscale' })).toHaveAttribute('href', 'https://tailscale.com/download')
  expect(bridge.inviteRemote).not.toHaveBeenCalled()
  bridge.inviteRemote.mockRejectedValueOnce(new Error('No Tailscale address'))
  await user.click(button('生成配对邀请'))
  expect(bridge.inviteRemote).toHaveBeenCalledExactlyOnceWith(pixel.id)
  expect(screen.getByRole('alert')).toHaveTextContent('No Tailscale address')
  bridge.inviteRemote.mockImplementationOnce(async () => publish({ tailscale, invitation: remoteInvitation }))
  await user.click(button('生成配对邀请'))
  expect(bridge.inviteRemote).toHaveBeenLastCalledWith(pixel.id)
  expect(bridge.invite).not.toHaveBeenCalled()
  expect(screen.queryByRole('alert')).toBeNull()
  expect(screen.getByText(tailscale.host)).toBeInTheDocument()
  expect(screen.getByText(tailscale.pin)).toBeInTheDocument()
  expect(qr()).toBeInTheDocument()
  await user.click(button('取消邀请'))
  expect(bridge.cancel).toHaveBeenCalledOnce()
  expect(button(/Pixel.*离线/)).toHaveAttribute('aria-current', 'true')
})

it('targets the invited LAN grant on reopening and cancels the pending request before switching phones', async () => {
  const { user, bridge, open, emit } = setup({ phones: [iphone, pixel], tailscale, invitation: remoteInvitation })
  await open()
  emit({ invitation: null, pending })
  expect(button(/Pixel.*离线/)).toHaveAttribute('aria-current', 'true')
  expect(screen.getByRole('checkbox', { name: 'Beta' })).toBeInTheDocument()
  expect(screen.queryByRole('checkbox', { name: 'Alpha' })).toBeNull()
  await user.click(button(/iPhone.*离线/))
  expect(bridge.cancel).toHaveBeenCalledOnce()
  expect(bridge.answer).not.toHaveBeenCalled()
  expect(button(/iPhone.*离线/)).toHaveAttribute('aria-current', 'true')
})

it('returns to the remote target after approval without implying an active connection', async () => {
  const { bridge, open, publish, approve } = setup({ phones: [iphone, pixel], tailscale, pending })
  await open()
  bridge.answer.mockImplementationOnce(async () =>
    publish({ ...idle, phones: [iphone, { ...pixel, remote: { ...remote, botIds: pixel.botIds } }] }),
  )
  await approve('允许远程访问')
  expect(bridge.answer).toHaveBeenCalledExactlyOnceWith(pending.id, { code: '123456', botIds: ['two'] })
  expect(button(/Pixel.*离线/)).toHaveAttribute('aria-current', 'true')
  expect(button(/^远程权限/)).toBeInTheDocument()
  expect(entry()).toHaveAccessibleName('设备 · 已配对 2 台 · 全部离线')
})

it('pauses only the confirmed remote grant, keeps LAN connected and waits for a session after resume', async () => {
  const local = { ...iphone, isOnline: true }
  const { user, bridge, open, publish, confirm } = setup({
    phones: [pixel, { ...local, remote: { ...remote, isOnline: true } }],
  })
  await open()
  await user.click(button(/^iPhone.*远程在线/))
  await user.click(button('暂停远程访问'))
  expect(bridge.setRemoteEnabled).not.toHaveBeenCalled()
  bridge.setRemoteEnabled.mockImplementation(async (_id, isEnabled) =>
    publish({ phones: [pixel, { ...local, remote: { ...remote, isEnabled } }] }),
  )
  await confirm('暂停「iPhone」的远程访问？', '暂停远程访问')
  expect(bridge.setRemoteEnabled).toHaveBeenCalledExactlyOnceWith(remote.id, false)
  expect(entry()).toHaveAccessibleName('设备 · iPhone · 局域网在线')
  expect(dialog()).toHaveTextContent('已暂停')
  await user.click(button('恢复远程访问'))
  expect(bridge.setRemoteEnabled).toHaveBeenLastCalledWith(remote.id, true)
  expect(bridge.setEnabled).not.toHaveBeenCalled()
  expect(screen.getByTitle(/将手机切到蜂窝网络/)).toHaveTextContent('已开启')
  expect(entry()).toHaveAccessibleName('设备 · iPhone · 局域网在线')
})

it('retries a disconnected Tailscale grant or pauses it from the menu without enabling LAN access', async () => {
  const { user, bridge, open, confirm } = setup({ phones: [{ ...iphone, remote: { ...remote, isAvailable: false } }] })
  await open()
  expect(entry()).toHaveAccessibleName('设备 · Tailscale 未连接')
  expect(dialog()).toHaveTextContent('0 / 1 在线')
  expect(screen.queryByRole('button', { name: '恢复远程访问' })).toBeNull()
  bridge.setRemoteEnabled.mockRejectedValueOnce(new Error('Retry failed'))
  await user.click(button('重试连接'))
  expect(bridge.setRemoteEnabled).toHaveBeenCalledExactlyOnceWith(remote.id, true)
  expect(screen.getByRole('alert')).toHaveTextContent('Retry failed')
  await user.click(button('iPhone 的更多操作'))
  await user.click(screen.getByRole('menuitem', { name: /暂停远程访问/ }))
  expect(bridge.setRemoteEnabled).toHaveBeenCalledOnce()
  await confirm('暂停「iPhone」的远程访问？', '暂停远程访问')
  expect(bridge.setRemoteEnabled).toHaveBeenLastCalledWith(remote.id, false)
  expect(bridge.setEnabled).not.toHaveBeenCalled()
})

it('lets the user check the local Mac address and fingerprint without revealing the one-time code in the details', async () => {
  const { open } = setup({ invitation })
  await open()
  const details = screen.getByText(/请核对电脑身份/).closest('details')
  expect(details).toHaveTextContent('192.168.1.2')
  expect(details).toHaveTextContent('local')
  expect(details).not.toHaveTextContent('invitation')
})

it('invalidates the code when the phone exits during approval and offers a fresh invitation', async () => {
  const { open, user, bridge, emit } = setup({ pending })
  await open()
  await user.type(screen.getByLabelText('手机上的 6 位核对码'), '123456')
  emit({ pending: null, isInterrupted: true })
  expect(screen.getByRole('alert')).toHaveTextContent('配对连接已中断')
  expect(screen.queryByDisplayValue('123456')).toBeNull()
  expect(screen.queryByText('邀请已过期')).toBeNull()
  await user.click(button('重新邀请'))
  expect(qr()).toBeInTheDocument()
  expect(bridge.answer).not.toHaveBeenCalled()
})

it('does not offer remote pairing when the local grant has no active bots', async () => {
  const { user, open, bridge } = setup({ bots: [] })
  await open()
  expect(button('设置远程访问')).toBeDisabled()
  expect(screen.getByText('没有可用的 Bot。')).toBeInTheDocument()
  await user.click(button('iPhone 的更多操作'))
  await user.click(screen.getByRole('menuitem', { name: '设置远程访问' }))
  expect(screen.queryByRole('button', { name: '生成配对邀请' })).toBeNull()
  expect(bridge.inviteRemote).not.toHaveBeenCalled()
})

it('dismisses the selected phone menu when the same trigger is pressed again', async () => {
  const { user, open } = setup()
  await open()
  const more = button('iPhone 的更多操作')
  await user.click(more)
  expect(screen.getByRole('menu')).toBeInTheDocument()
  await user.click(more)
  await waitFor(() => expect(screen.queryByRole('menu')).toBeNull())
  expect(dialog()).toBeVisible()
})

it('returns to the selected phone on Escape and dismisses its window on the next Escape', async () => {
  const { user, open } = setup({ phones: [iphone, pixel] })
  await open()
  await user.click(button(/^Pixel/))
  await user.click(button(/^局域网权限/))
  const cancel = () => fireEvent(dialog(), new Event('cancel', { cancelable: true }))
  cancel()
  expect(screen.getByRole('heading', { name: 'Pixel' })).toBeInTheDocument()
  cancel()
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
})

it('keeps the current local approval when another phone unpairs and resets it for the next request', async () => {
  const { user, open, emit } = setup({ pending })
  await open()
  await user.type(screen.getByLabelText('手机上的 6 位核对码'), '123456')
  await user.click(screen.getByRole('checkbox', { name: 'Alpha' }))
  await user.click(button('权限 · 0'))
  await user.click(screen.getByRole('checkbox', { name: /查看近期对话/ }))
  emit({ phones: [] })
  expect(screen.getByLabelText('手机上的 6 位核对码')).toHaveValue('123456')
  expect(button('权限 · 1')).toHaveAttribute('aria-pressed', 'true')
  expect(button('选择 Bot · 1')).toBeInTheDocument()
  emit({ pending: { ...pending, id: 'next' } })
  expect(screen.getByLabelText('手机上的 6 位核对码')).toHaveValue('')
  expect(button('权限 · 0')).toBeInTheDocument()
  expect(button('选择 Bot · 0')).toBeInTheDocument()
})
